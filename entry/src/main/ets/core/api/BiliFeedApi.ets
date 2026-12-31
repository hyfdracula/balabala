import { AiContentLabel, ContentNoticeInfo } from '../../common/AiContentLabel';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import {
  buildBatchResourceInfosQuery,
  extractAppFeedPubdate,
  parseBatchResourcePubdates,
  VideoPubdateCache
} from '../../common/CoverPubTimePolicy';
import {
  extractAppFeedViewCount,
  extractStandardFeedViewCount,
  parseFeedCountText
} from '../../common/CoverViewCountPolicy';
import { DiagLog } from '../../common/DiagLog';
import {
  extractAppFollowAndBadge,
  extractWebFollowAndBadge,
  FollowedUpLabel,
  RawFollowReasonExtraction
} from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { extractOfficialVerifyFromUserRaw, OfficialVerifyInfo } from '../../common/OfficialVerifyRules';
import { BangumiCardItem, SearchArticleItem, SearchUpItem, VideoCardItem } from '../../common/Types';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { avToBv, bvToAv, md5Hex } from '../net/Md5';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { WatchProgressSync } from '../storage/WatchProgressSync';
import { VideoTagHydrator } from './VideoTagHydrator';
import {
  BILI_GRPC_BASE,
  buildAppGrpcHeaders,
  decodeGrpcStatusFromHeaders,
  frameGrpcPayload,
  GrpcStatusDecoded,
  GrpcUnframeResult,
  unframeGrpcPayload
} from './BiliReplyGrpcCodec';
import {
  BILI_GRPC_SEARCH_ALL,
  decodeSearchAllReply,
  decodeUriVideoMeta,
  encodeSearchAllReq,
  extractCorrectedKeywordFromSuggest,
  GrpcSearchAuthorRaw,
  GrpcSearchBangumiRaw,
  GrpcSearchVideoRaw,
  isSupportedAppSearchVideoGoto,
  isValidWebSearchVideoRaw,
  mapDurationToGrpcDurationList,
  mapWebOrderToGrpcSearchOrder,
  mergeGrpcAuthorsIntoUps,
  mergeUniqueSearchBangumis,
  parseInlineRelativePtime,
  parseSearchDurationText,
  SearchAllGrpcDecoded,
  UriVideoMetaDecoded
} from './BiliSearchGrpcCodec';
import {
  storyNormalizeVideoKey,
  storySelectStaleFallback,
  storyShouldResetCursorSession
} from '../../feature/story/StoryFeedRules';
import {
  AppFeedCursorRequest,
  AppFeedCursorState,
  AppFeedIdxBounds,
  RcmdPartitionResult,
  StoryContinuationStore,
  StoryDegradationKind,
  advanceAppFeedCursor,
  buildAppDisplayIdHeader,
  buildAppTraceId,
  buildNativeStoryQueryParams,
  buildNativeStoryRelateParams,
  classifyStoryResponseDegradation,
  createAppFeedCursor,
  extractAppFeedIdxBounds,
  extractStoryBatchTrackId,
  partitionRcmdCandidates,
  resolveAppFeedRequestCursor,
  sanitizeStoryTrackId,
  selectRcmdBackfill
} from '../../feature/story/StoryProtocolHelpers';
import {
  resolveRcmdFallbackSource,
  shouldAdoptWebMid0RetryResponse,
  shouldContinueRcmdLoop,
  shouldRecoverStagnantAppLoadMoreCursor
} from '../../feature/home/HomeFeedLoadMoreRules';
import {
  buildWebLastShowlist,
  generateWebRcmdUniqId,
  resolveWebRcmdFreshType
} from '../../feature/home/HomeRcmdQualityRules';
import {
  LiveAreaGroup,
  LiveAreaGroupsResult,
  parseLiveAreaGroups
} from '../../feature/home/HomeSubChannelRules';
import {
  resolveBiliUserSearchKeyword,
  sortSearchUpsByKeyword
} from '../../feature/search/SearchFeaturedUpRules';
import {
  clampSearchHotLimit,
  parseSearchHotItemList,
  SEARCH_HOT_FULL_LIMIT,
  SEARCH_HOT_PREVIEW_LIMIT,
  SearchHotItem
} from '../../feature/search/SearchHotRules';
import {
  SEARCH_ARTICLE_CATEGORY_DEFAULT,
  SEARCH_ARTICLE_ORDER_DEFAULT,
  SEARCH_ARTICLE_PAGE_SIZE,
  detectSearchArticleHasMore,
  isSearchArticleRateLimitedPayload,
  normalizeSearchArticleCategoryId,
  normalizeSearchArticleOrder,
  parseSearchArticleItem
} from '../../feature/search/SearchArticleRules';
import { BiliAuthApi } from './BiliAuthApi';
import { BiliUpSpaceApi } from './BiliUpSpaceApi';

const LIVE_APP_KEY: string = '1d8b6e7d45233436';
const LIVE_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';
const LIVE_APP_UA: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2';
const LIVE_APP_STATISTICS: string = '{"appId":1,"platform":3,"version":"8.43.0","abtest":""}';

function generateAppSessionId(): string {
  const seed: string = String(Date.now()) + '_' + String(Math.random()) + '_' + String(Math.random());
  return md5Hex(seed).substring(0, 8);
}

function buildAppFeedHeaders(accessKey: string, mid: number, sessionId: string = ''): Record<string, string> {
  const appBuvid: string = BiliHttp.appBuvid();
  const headers: Record<string, string> = {
    '__no_cookie__': '1',
    'user-agent': LIVE_APP_UA,
    'buvid': appBuvid,
    'env': 'prod',
    'app-key': 'android64',
    'x-bili-aurora-zone': 'sh001',
    'x-bili-trace-id': buildAppTraceId()
  };
  const dispHeader: string = buildAppDisplayIdHeader(appBuvid);
  if (dispHeader !== '') {
    headers['display-id'] = dispHeader;
  }
  if (sessionId !== '') {
    headers['session_id'] = sessionId;
  }
  if (accessKey !== '' && mid > 0) {
    headers['x-bili-mid'] = String(Math.floor(mid));
    const eid: string = BiliHttp.auroraEid(mid);
    if (eid !== '') {
      headers['x-bili-aurora-eid'] = eid;
    }
  }
  return headers;
}

function signLiveAppParams(params: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = LIVE_APP_KEY;
  out['build'] = '8430300';
  if (out['device'] === undefined || out['device'] === '') {
    out['device'] = 'android';
  }
  out['mobi_app'] = 'android';
  out['platform'] = 'android';
  out['ts'] = String(Math.floor(Date.now() / 1000));
  const sorted: string[] = Object.keys(out).sort();
  const parts: string[] = [];
  for (let i = 0; i < sorted.length; i++) {
    const k: string = sorted[i];
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
  }
  out['sign'] = md5Hex(parts.join('&') + LIVE_APP_SEC);
  return out;
}

export interface SearchResultBundle {
  videos: VideoCardItem[];
  ups: SearchUpItem[];
  bangumis: BangumiCardItem[];
  lives: VideoCardItem[];
  articles: SearchArticleItem[];
  articlesOk: boolean;
  articleHasMore: boolean;
  articleTotalCount: number;
  error: string;
  nextCursor?: string;
  hasMore?: boolean;
  correctedKeyword?: string;
  source?: string;
}

export interface SearchArticlesResult {
  items: SearchArticleItem[];
  ok: boolean;
  hasMore: boolean;
  totalCount: number;
  rawCount: number;
  rateLimited: boolean;
  error: string;
}

interface AppRestSearchOutcome {
  videos: VideoCardItem[];
  authors: SearchUpItem[];
  correctedKeyword: string;
  hasMore: boolean;
}

export interface FeedResult {
  items: VideoCardItem[];
  error: string;
  sourceLabel?: string;
  degradedToGuest?: boolean;
  freshCount?: number;
  noMore?: boolean;
  rawCount?: number;
}

export interface BangumiFeedResult {
  items: BangumiCardItem[];
  hasNext: boolean;
  rawCount: number;
  error: string;
}

interface StoryBatchOutcome {
  fresh: VideoCardItem[];
  stale: VideoCardItem[];
  degraded?: boolean;
  lastTrackId?: string;
  lastAid?: number;
}

const STORY_STALE_COOLDOWN_SEC: number = 6 * 60 * 60;

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

function asStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function parseDurationText(raw: string): number {
  const parts: string[] = raw.split(':');
  if (parts.length === 2) {
    return asNum(parts[0]) * 60 + asNum(parts[1]);
  }
  if (parts.length === 3) {
    return asNum(parts[0]) * 3600 + asNum(parts[1]) * 60 + asNum(parts[2]);
  }
  return asNum(raw);
}

function parseCountText(v: Object | undefined | null): number {
  return parseFeedCountText(v);
}

function parseOptionalCount(v: Object | undefined | null): number | undefined {
  if (v === undefined || v === null) {
    return undefined;
  }
  if (typeof v === 'string') {
    const trimmed: string = v.trim();
    if (trimmed === '' || trimmed === '-') {
      return undefined;
    }
  }
  return parseCountText(v);
}

/**
 * 从多个候选统计节点（如 `stat` -> `player_args` -> 卡片顶层对象）提取可选计数字段：
 * - 优先命中首个正数值，避免 `stat` 对象存在但缺键或填占位 `0` 时遮蔽 `player_args`/顶层的真实数量；
 * - 若所有节点均无正数，则回退首个显式非空值（供后续判定是否存在字段）。
 */
function pickRawOptionalStat(
  primary: Record<string, Object> | null,
  secondary: Record<string, Object> | null,
  tertiary: Record<string, Object> | null,
  key: string,
  altKey: string = ''
): Object | undefined {
  const sources: Array<Record<string, Object> | null> = [primary, secondary, tertiary];
  let fallback: Object | undefined = undefined;
  for (let i = 0; i < sources.length; i++) {
    const src: Record<string, Object> | null = sources[i];
    if (src === null) {
      continue;
    }
    const candidates: Array<Object | undefined> = altKey !== ''
      ? [src[key], src[altKey]]
      : [src[key]];
    for (let j = 0; j < candidates.length; j++) {
      const val: Object | undefined = candidates[j];
      const parsed: number | undefined = parseOptionalCount(val);
      if (parsed !== undefined) {
        if (parsed > 0) {
          return val;
        }
        if (fallback === undefined) {
          fallback = val;
        }
      }
    }
  }
  return fallback;
}

function isBlockedVideo(item: VideoCardItem, blockedMids: number[], blockedKws: string[]): boolean {
  if (item.ownerMid > 0 && blockedMids.indexOf(item.ownerMid) >= 0) {
    return true;
  }
  if (blockedKws.length > 0) {
    const low: string = item.title.toLowerCase();
    for (let i = 0; i < blockedKws.length; i++) {
      const kw: string = blockedKws[i].trim().toLowerCase();
      if (kw !== '' && low.indexOf(kw) >= 0) {
        return true;
      }
    }
  }
  return false;
}

function parseStandardVideo(
  raw: Record<string, Object>,
  idxPrefix: string,
  idx: number,
  stableByVideoKey: boolean = false
): VideoCardItem | null {
  const rawBvid: string = asStr(raw['bvid']);
  const aid: number = asNum(raw['aid'] ?? raw['id']);
  const bvid: string = rawBvid !== '' ? rawBvid : (aid > 0 ? avToBv(aid) : '');
  if (bvid === '' && aid <= 0) {
    return null;
  }
  const owner: Record<string, Object> | null = asObj(raw['owner']);
  const stat: Record<string, Object> | null = asObj(raw['stat']);
  const followExtract: RawFollowReasonExtraction = extractWebFollowAndBadge(raw);
  const dim: Record<string, Object> | null = asObj(raw['dimension']);
  let dimW: number | undefined = undefined;
  let dimH: number | undefined = undefined;
  if (dim !== null) {
    const rw: number = asNum(dim['width']);
    const rh: number = asNum(dim['height']);
    const rot: number = asNum(dim['rotate']);
    if (rw > 0 && rh > 0) {
      const swap: boolean = rot === 1 || rot === 90 || rot === 270;
      dimW = swap ? rh : rw;
      dimH = swap ? rw : rh;
    }
  }
  if (dimW === undefined && asStr(raw['goto']) === 'vertical_av') {
    dimW = 720;
    dimH = 1280;
  }
  const badge: string = followExtract.cleanBadgeText;
  const rightsObj: Record<string, Object> | null = asObj(raw['rights']);
  const is360Card: boolean =
    (rightsObj !== null && (rightsObj['is_360'] === true || asNum(rightsObj['is_360']) === 1)) ||
    raw['is_360'] === true ||
    asNum(raw['is_360']) === 1;
  const rawCharge: boolean = ChargeContentLabel.detectFromRaw(raw) ||
    ChargeContentLabel.isChargeBadgeText(badge);
  if (bvid !== '' && rawCharge) {
    ChargeContentLabel.rememberVideoCharge(bvid, true);
  }
  const isCharge: boolean = rawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
  const stdNotice: ContentNoticeInfo = AiContentLabel.extractFromVideoRaw(raw);
  if (bvid !== '' && stdNotice.msg !== '') {
    AiContentLabel.rememberVideoNotice(bvid, stdNotice.msg, stdNotice.link);
  }
  const cachedStdNotice: ContentNoticeInfo | null = (stdNotice.msg === '' && bvid !== '')
    ? AiContentLabel.getCachedVideoNotice(bvid)
    : null;
  const effStdMsg: string = stdNotice.msg !== '' ? stdNotice.msg : (cachedStdNotice !== null ? cachedStdNotice.msg : '');
  const effStdLink: string = stdNotice.link !== '' ? stdNotice.link : (cachedStdNotice !== null ? cachedStdNotice.link : '');
  const videoKey: string = bvid !== '' ? bvid : String(aid);
  const rawReply: Object | undefined = pickRawOptionalStat(stat, raw, null, 'reply');
  const rawFav: Object | undefined = pickRawOptionalStat(stat, raw, null, 'favorite', 'favorites');
  const stdPubdate: number = asNum(raw['pubdate']) || asNum(raw['senddate']);
  if (aid > 0 && stdPubdate > 0) {
    VideoPubdateCache.rememberSilent(aid, stdPubdate);
  }
  const item: VideoCardItem = {
    id: stableByVideoKey ? (idxPrefix + '_' + videoKey) : (idxPrefix + '_' + videoKey + '_' + idx),
    bvid: bvid,
    aid: aid,
    cid: asNum(raw['cid']),
    title: Format.stripHtml(asStr(raw['title'])),
    cover: Format.imgUrl(asStr(raw['pic']), 480),
    ownerName: owner !== null ? asStr(owner['name']) : asStr(raw['author']),
    ownerMid: owner !== null ? asNum(owner['mid']) : asNum(raw['mid']),
    ownerFace: owner !== null && asStr(owner['face']) !== ''
      ? Format.imgUrl(asStr(owner['face']), 100)
      : Format.imgUrl(asStr(raw['upic']), 100),
    viewCount: extractStandardFeedViewCount(stat, raw),
    danmakuCount: stat !== null
      ? parseCountText(stat['danmaku'] ?? stat['danmakus'])
      : parseCountText(raw['video_review'] ?? raw['danmaku']),
    likeCount: stat !== null ? asNum(stat['like']) : asNum(raw['like']),
    replyCount: parseOptionalCount(rawReply),
    favoriteCount: parseOptionalCount(rawFav),
    duration: typeof raw['duration'] === 'string'
      ? parseDurationText(raw['duration'] as string)
      : asNum(raw['duration']),
    pubdate: stdPubdate,
    tname: asStr(raw['tname']) !== '' ? asStr(raw['tname']) : asStr(raw['tname_v2']),
    badgeText: badge,
    isLive: false,
    roomId: 0,
    progressSec: 0,
    width: dimW,
    height: dimH,
    isChargeOnly: isCharge,
    tid: asNum(raw['tid']) > 0 ? asNum(raw['tid']) : (asNum(raw['tid_v2']) > 0 ? asNum(raw['tid_v2']) : undefined),
    trackId: asStr(raw['track_id']) !== '' ? asStr(raw['track_id']) : undefined,
    is360: is360Card,
    argueMsg: effStdMsg !== '' ? effStdMsg : undefined,
    argueLink: effStdLink !== '' ? effStdLink : undefined,
    isAigc: AiContentLabel.isAiNotice(effStdMsg) ? true : undefined,
    isFollowed: followExtract.explicitFollowed
  };
  return item;
}

/**
 * 首页四大内容流（推荐 / 热门[含每周必看与入站必刷] / 排行榜 / 直播）与搜索 API。
 */
export class BiliFeedApi {
  private static webFreshHourBucket: number = 0;
  private static webFreshIdx1h: number = 0;
  private static webSessionBrush: number = 0;
  private static webFetchRow: number = 1;
  private static webFeedStarted: boolean = false;
  private static webUniqId: string = '';
  private static recentShownAids: string[] = [];
  private static recentWatchedAids: string[] = [];
  private static homeAppCursor: AppFeedCursorState = createAppFeedCursor();
  private static storyAppCursor: AppFeedCursorState = createAppFeedCursor();
  private static storySessionId: string = '';
  private static storyGlobalDisplaySeq: number = 0;
  private static storyLastFetchAtMs: number = 0;
  private static storyLastTrackId: string = '';
  private static storyLastSeedAid: number = 0;
  private static inflightPubdateAids: Set<number> = new Set<number>();
  private static missPubdateAt: Map<number, number> = new Map<number, number>();
  private static batchPubdateBackoffUntil: number = 0;
  private static liveAreaGroupsCache: LiveAreaGroup[] = [];

  /** 账号身份指纹（用于隔离近期推荐去重记录，与 HomeRcmdCache 保持一致） */
  static currentAuthIdentity(): string {
    return BiliHttp.authIdentityTag();
  }

  /** 统一视频去重键（优先规范化 BV，缺失时由 aid 转换，杜绝同视频按 bvid/aid 或 bv1 大小写漏重） */
  static canonicalVideoKey(item: VideoCardItem): string {
    const cleanBv: string = storyNormalizeVideoKey(item.bvid);
    if (cleanBv !== '') {
      return cleanBv;
    }
    if (item.aid > 0) {
      const bv: string = avToBv(item.aid);
      return bv !== '' ? storyNormalizeVideoKey(bv) : ('aid_' + String(item.aid));
    }
    return item.id.trim();
  }

  private static ensureAppCursorSessionId(cursor: AppFeedCursorState): string {
    if (cursor.sessionId === '') {
      cursor.sessionId = generateAppSessionId();
    }
    return cursor.sessionId;
  }

  private static ensureStorySessionId(): string {
    if (BiliFeedApi.storySessionId === '') {
      BiliFeedApi.storySessionId = generateAppSessionId();
    }
    return BiliFeedApi.storySessionId;
  }

  static getStoryLastTrackId(): string {
    return BiliFeedApi.storyLastTrackId;
  }

  static getStoryLastSeedAid(): number {
    return BiliFeedApi.storyLastSeedAid;
  }

  static restoreStoryCursorHints(trackId: string, anchorAid: number): void {
    const cleanTrack: string = sanitizeStoryTrackId(trackId);
    if (cleanTrack !== '') {
      BiliFeedApi.storyLastTrackId = cleanTrack;
    }
    if (Number.isFinite(anchorAid) && anchorAid > 0) {
      BiliFeedApi.storyLastSeedAid = Math.floor(anchorAid);
    }
  }

  /**
   * 进入 Story 页面时决定是否轮换服务端 session_id 与归零 display_id：
   * - 仅在冷启动、闲置超 15 分钟、时钟回拨或游标触顶时重置，首拉发 pull='1'；
   * - 同账号短时退出重进延续原 session_id / trackid 并继续单调递增 display_id（pull='0'），杜绝重进后反复拉回第 1 页旧视频。
   */
  static beginNewStorySession(): void {
    const nowMs: number = Date.now();
    if (BiliFeedApi.storySessionId === '' ||
      storyShouldResetCursorSession(BiliFeedApi.storyLastFetchAtMs, nowMs, BiliFeedApi.storyGlobalDisplaySeq)) {
      BiliFeedApi.storySessionId = generateAppSessionId();
      BiliFeedApi.storyGlobalDisplaySeq = 0;
      BiliFeedApi.storyLastTrackId = '';
    }
  }

  /** 账号切换、推荐源切换或登出时重置推荐会话游标与近期曝光记录 */
  static resetRcmdSession(): void {
    BiliFeedApi.webFreshHourBucket = 0;
    BiliFeedApi.webFreshIdx1h = 0;
    BiliFeedApi.webSessionBrush = 0;
    BiliFeedApi.webFetchRow = 1;
    BiliFeedApi.webFeedStarted = false;
    BiliFeedApi.webUniqId = '';
    BiliFeedApi.recentShownAids = [];
    BiliFeedApi.recentWatchedAids = [];
    BiliFeedApi.homeAppCursor = createAppFeedCursor(generateAppSessionId());
    BiliFeedApi.storyAppCursor = createAppFeedCursor(generateAppSessionId());
    BiliFeedApi.storySessionId = generateAppSessionId();
    BiliFeedApi.storyGlobalDisplaySeq = 0;
    BiliFeedApi.storyLastFetchAtMs = 0;
    BiliFeedApi.storyLastTrackId = '';
    BiliFeedApi.storyLastSeedAid = 0;
    BiliFeedApi.storyFreshIdx = 0;
    BiliFeedApi.storyWebFreshIdx = 0;
    BiliFeedApi.missPubdateAt.clear();
    StoryContinuationStore.shared.clear();
  }

  /**
   * 批量补全缺失的稿件发布时间（主要针对 B 站 App 推荐流 `/x/v2/feed/index` 不下发 `pubdate` 的协议缺失）：
   * - 单批最多 30 个 `aid`，优先走轻量公开接口 `/x/v3/fav/resource/infos`（约 55ms），异常或 0 命中时自动回退
   *   `/medialist/gateway/base/resource/infos`；
   * - 固定携带 `__guest__: '1'`（仅附带 `buvid3`/`buvid4` 防 412，不带 `SESSDATA`），登录态与游客模式均安全可用；
   * - 具备在途 aid 去重、3 分钟未命中冷却与 60 秒风控退避，结果写入 `VideoPubdateCache` 触发在屏卡片原位刷新。
   */
  static async syncBatchVideoPubdates(items: VideoCardItem[]): Promise<boolean> {
    if (items.length === 0) {
      return false;
    }
    const cachedApplied: number = VideoPubdateCache.applyCachedPubdates(items);
    const now: number = Date.now();
    if (now < BiliFeedApi.batchPubdateBackoffUntil) {
      return cachedApplied > 0;
    }
    const missing: number[] = VideoPubdateCache.collectMissingAids(items, 60);
    if (missing.length === 0) {
      return cachedApplied > 0;
    }
    const missCooldownMs: number = 3 * 60 * 1000;
    const pending: number[] = [];
    for (let i = 0; i < missing.length; i++) {
      const aid: number = missing[i];
      if (BiliFeedApi.inflightPubdateAids.has(aid)) {
        continue;
      }
      const lastMiss: number | undefined = BiliFeedApi.missPubdateAt.get(aid);
      if (lastMiss !== undefined && (now - lastMiss) < missCooldownMs) {
        continue;
      }
      pending.push(aid);
    }
    if (pending.length === 0) {
      return cachedApplied > 0;
    }
    for (let i = 0; i < pending.length; i++) {
      BiliFeedApi.inflightPubdateAids.add(pending[i]);
    }
    let anyUpdated: boolean = cachedApplied > 0;
    try {
      await BiliHttp.ensureBuvid();
      const hdrs: Record<string, string> = {
        '__guest__': '1',
        'referer': 'https://www.bilibili.com/'
      };
      const chunkSize: number = 30;
      for (let off = 0; off < pending.length; off += chunkSize) {
        if (Date.now() < BiliFeedApi.batchPubdateBackoffUntil) {
          break;
        }
        const chunk: number[] = pending.slice(off, off + chunkSize);
        const query: string = buildBatchResourceInfosQuery(chunk, chunkSize);
        if (query === '') {
          continue;
        }
        let res: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/v3/fav/resource/infos',
          { 'resources': query },
          hdrs
        );
        let parsed: Map<number, number> = (res.ok && res.raw !== null)
          ? parseBatchResourcePubdates(res.raw['data'])
          : new Map<number, number>();
        if (parsed.size === 0) {
          const fallbackRes: HttpJsonResult = await BiliHttp.getJson(
            BILI_API_BASE + '/medialist/gateway/base/resource/infos',
            { 'resources': query },
            hdrs
          );
          if (fallbackRes.ok && fallbackRes.raw !== null) {
            res = fallbackRes;
            parsed = parseBatchResourcePubdates(fallbackRes.raw['data']);
          } else if (!res.ok) {
            res = fallbackRes;
          }
        }
        if (!res.ok || res.raw === null) {
          if (res.statusCode === 412 || res.code === -352 || res.code === -412) {
            BiliFeedApi.batchPubdateBackoffUntil = Date.now() + 60000;
          }
          DiagLog.record(
            'RCMD',
            'pubdate_batch_fail queried=' + String(chunk.length) +
              ' code=' + String(res.code) +
              ' status=' + String(res.statusCode)
          );
          break;
        }
        if (parsed.size > 0) {
          const remembered: number = VideoPubdateCache.rememberBatch(parsed);
          if (remembered > 0) {
            anyUpdated = true;
          }
        }
        const missNow: number = Date.now();
        if (BiliFeedApi.missPubdateAt.size > 500) {
          BiliFeedApi.missPubdateAt.clear();
        }
        for (let j = 0; j < chunk.length; j++) {
          const aid: number = chunk[j];
          if (parsed.has(aid)) {
            BiliFeedApi.missPubdateAt.delete(aid);
          } else {
            BiliFeedApi.missPubdateAt.set(aid, missNow);
          }
        }
        DiagLog.record(
          'RCMD',
          'pubdate_batch_ok queried=' + String(chunk.length) + ' resolved=' + String(parsed.size)
        );
      }
      if (VideoPubdateCache.applyCachedPubdates(items) > 0) {
        anyUpdated = true;
      }
    } finally {
      for (let i = 0; i < pending.length; i++) {
        BiliFeedApi.inflightPubdateAids.delete(pending[i]);
      }
    }
    return anyUpdated;
  }

  private static async hydrateMissingPubdatesBounded(items: VideoCardItem[], maxWaitMs: number): Promise<void> {
    if (items.length === 0) {
      return;
    }
    VideoPubdateCache.applyCachedPubdates(items);
    if (VideoPubdateCache.collectMissingAids(items, 60).length === 0) {
      return;
    }
    const syncTask: Promise<void> = BiliFeedApi.syncBatchVideoPubdates(items)
      .then(() => {})
      .catch(() => {});
    let timerId: number = -1;
    const timeoutTask: Promise<void> = new Promise<void>((resolve: () => void) => {
      timerId = setTimeout(() => {
        timerId = -1;
        resolve();
      }, Math.max(150, maxWaitMs));
    });
    await Promise.race([syncTask, timeoutTask]);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
    VideoPubdateCache.applyCachedPubdates(items);
  }

  /** 记录近期已观看视频 aid，下一次 Web 推荐请求通过 last_showlist 主动告知服务端排除已看视频 */
  static rememberWatchedAid(aid: number): void {
    if (!Number.isFinite(aid) || aid <= 0) {
      return;
    }
    const tag: string = 'av_' + String(Math.floor(aid));
    const idx: number = BiliFeedApi.recentWatchedAids.indexOf(tag);
    if (idx >= 0) {
      BiliFeedApi.recentWatchedAids.splice(idx, 1);
    }
    BiliFeedApi.recentWatchedAids.push(tag);
    if (BiliFeedApi.recentWatchedAids.length > 60) {
      BiliFeedApi.recentWatchedAids.splice(0, BiliFeedApi.recentWatchedAids.length - 60);
    }
  }

  private static rememberShownItems(items: VideoCardItem[]): void {
    for (let i = 0; i < items.length; i++) {
      const aid: number = items[i].aid;
      if (aid > 0) {
        const tag: string = 'av_' + String(aid);
        const existingIdx: number = BiliFeedApi.recentShownAids.indexOf(tag);
        if (existingIdx >= 0) {
          BiliFeedApi.recentShownAids.splice(existingIdx, 1);
        }
        BiliFeedApi.recentShownAids.push(tag);
      }
    }
    if (BiliFeedApi.recentShownAids.length > 120) {
      BiliFeedApi.recentShownAids.splice(0, BiliFeedApi.recentShownAids.length - 120);
    }
  }

  /** 尝试拉取 B 站 App 端推荐流（/x/v2/feed/index，登录态仅使用已校验匹配的 access_key，未通过鉴权时自动回退个性化 Web 推荐） */
  private static async fetchAppRecommendRaw(
    freshIdx: number,
    guestOnly: boolean = false,
    isRefresh: boolean = false,
    cursorOverride?: AppFeedCursorState,
    allowStagnantRecovery: boolean = true
  ): Promise<VideoCardItem[]> {
    const wantsAuth: boolean = !guestOnly && BiliHttp.hasLoginCookie();
    let accessKey: string = wantsAuth ? await BiliAuthApi.ensureAppAccessKey() : '';
    if (wantsAuth && accessKey === '') {
      // 已登录但缺少通过校验的 App 凭据时，拒绝以游客身份拉取热门流污染首页，交给外层自动回退个性化 Web 推荐
      DiagLog.record('RCMD', 'app_skip_no_ak');
      return [];
    }
    const cursor: AppFeedCursorState = cursorOverride !== undefined ? cursorOverride : BiliFeedApi.homeAppCursor;
    const prevBottomIdx: number = cursor.bottomIdx;

    const executeAppRequest = async (ak: string): Promise<HttpJsonResult> => {
      // 对齐官方 Android PegasusViewModel 双端游标规则：
      // 下拉刷新传首卡最大 idx（topIdx）+ flush=6 上行推进；上拉加载传末卡最小 idx（bottomIdx）+ flush=8 下行推进；
      // 严禁刷新误传末卡最小 idx 导致游标倒退重扫已返回区间。
      const reqCursor: AppFeedCursorRequest = resolveAppFeedRequestCursor(cursor, isRefresh);
      const baseParams: Record<string, string> = {
        'c_locale': 'zh_CN',
        'channel': 'master',
        'column': '2',
        'device': 'phone',
        'disable_rcmd': '0',
        'flush': reqCursor.flush,
        'fnval': '976',
        'fnver': '0',
        'force_host': '2',
        'fourk': '1',
        'idx': reqCursor.idx,
        'login_event': reqCursor.loginEvent,
        'network': 'wifi',
        'player_net': '1',
        'pull': reqCursor.pull,
        'qn': '32',
        'recsys_mode': '0',
        's_locale': 'zh_CN',
        'splash_id': '',
        'statistics': LIVE_APP_STATISTICS
      };
      if (ak !== '') {
        baseParams['access_key'] = ak;
      }
      const reqParams: Record<string, string> = signLiveAppParams(baseParams);
      const reqMid: number = wantsAuth ? BiliHttp.cookieMid() : 0;
      const headers: Record<string, string> = buildAppFeedHeaders(ak, reqMid, BiliFeedApi.ensureAppCursorSessionId(cursor));
      return await BiliHttp.getJson(
        'https://app.bilibili.com/x/v2/feed/index',
        reqParams,
        headers
      );
    };

    let res: HttpJsonResult = await executeAppRequest(accessKey);
    const reqMidCheck: number = wantsAuth ? BiliHttp.cookieMid() : 0;
    const authErr1: boolean = (!res.ok || res.raw === null) && (res.code === -101 || res.code === -663) && wantsAuth && accessKey !== '';
    const degKind1: StoryDegradationKind = (res.ok && wantsAuth && accessKey !== '' && reqMidCheck > 0)
      ? classifyStoryResponseDegradation(res.raw, reqMidCheck)
      : 'ok';
    const guestDeg1: boolean = degKind1 === 'guest_auth_degraded';
    if (authErr1 || guestDeg1) {
      const refreshedKey: string = await BiliAuthApi.ensureAppAccessKey(true);
      if (refreshedKey !== '' && refreshedKey !== accessKey) {
        accessKey = refreshedKey;
        res = await executeAppRequest(accessKey);
        const retryDeg: StoryDegradationKind = (res.ok && res.raw !== null && reqMidCheck > 0)
          ? classifyStoryResponseDegradation(res.raw, reqMidCheck)
          : 'ok';
        const stillDeg: boolean = !res.ok || res.raw === null || retryDeg === 'guest_auth_degraded';
        if (stillDeg) {
          BiliAuthApi.invalidateAppAccessKey(guestDeg1 ? 'app_rcmd_mid0_retry' : ('app_rcmd code=' + String(res.code)));
          return [];
        }
      } else {
        if (refreshedKey === '') {
          BiliAuthApi.invalidateAppAccessKey(guestDeg1 ? 'app_rcmd_mid0' : ('app_rcmd code=' + String(res.code)));
        }
        return [];
      }
    }
    if (!res.ok || res.raw === null) {
      if ((res.code === -101 || res.code === -663) && accessKey !== '') {
        BiliAuthApi.invalidateAppAccessKey('app_rcmd code=' + String(res.code));
      }
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['items'] : undefined;
    if (!Array.isArray(rawList)) {
      if (allowStagnantRecovery && shouldRecoverStagnantAppLoadMoreCursor(prevBottomIdx, 0, 0, isRefresh)) {
        DiagLog.record('RCMD', 'app_bottom_cursor_recover_empty prev=' + String(prevBottomIdx));
        cursor.bottomIdx = 0;
        return await BiliFeedApi.fetchAppRecommendRaw(freshIdx + 1, guestOnly, true, cursor, false);
      }
      return [];
    }
    const bounds: AppFeedIdxBounds = extractAppFeedIdxBounds(rawList as Object[]);
    const out: VideoCardItem[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const cardGoto: string = asStr(obj['card_goto']);
      if (cardGoto !== 'av' && cardGoto !== 'vertical_av') {
        continue;
      }
      const args: Record<string, Object> | null = asObj(obj['args']);
      const playerArgs: Record<string, Object> | null = asObj(obj['player_args']);
      const aid: number = playerArgs !== null ? asNum(playerArgs['aid']) : asNum(obj['param']);
      const cid: number = playerArgs !== null ? asNum(playerArgs['cid']) : 0;
      if (aid <= 0) {
        continue;
      }
      const rawBv: string = asStr(obj['bvid']) !== ''
        ? asStr(obj['bvid'])
        : (playerArgs !== null ? asStr(playerArgs['bvid']) : '');
      const bvid: string = rawBv !== '' ? rawBv : avToBv(aid);
      const coverTxt2: string = asStr(obj['cover_left_text_2']).trim();
      const coverIcon2: number = asNum(obj['cover_left_icon_2']);
      const coverDesc2: string = asStr(obj['cover_left_2_content_description']);
      const appStat: Record<string, Object> | null = asObj(obj['stat']);
      const appLikeRaw: Object | undefined = pickRawOptionalStat(appStat, playerArgs, obj, 'like');
      const appLike: number = appLikeRaw !== undefined ? parseCountText(appLikeRaw) : 0;
      const appReply: number | undefined = parseOptionalCount(pickRawOptionalStat(appStat, playerArgs, obj, 'reply'));
      const appFavorite: number | undefined = parseOptionalCount(
        pickRawOptionalStat(appStat, playerArgs, obj, 'favorite', 'favorites')
      );
      let appDanmaku: number = appStat !== null ? parseCountText(appStat['danmaku'] ?? appStat['danmakus']) : 0;
      if (appDanmaku <= 0 && coverTxt2 !== '') {
        const isDanmakuSlot: boolean = coverDesc2.indexOf('弹幕') >= 0 ||
          coverIcon2 === 3 ||
          (coverIcon2 === 0 && coverDesc2 === '');
        if (isDanmakuSlot) {
          appDanmaku = parseCountText(coverTxt2);
        }
      }
      const durTxt: string = asStr(obj['cover_right_text']);
      const appFollowExt: RawFollowReasonExtraction = extractAppFollowAndBadge(obj);
      const rawChargeApp: boolean = ChargeContentLabel.detectFromRaw(obj) ||
        ChargeContentLabel.isChargeBadgeText(appFollowExt.cleanBadgeText);
      if (bvid !== '' && rawChargeApp) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const isChargeApp: boolean = rawChargeApp || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      const appDim: Record<string, Object> | null = asObj(obj['dimension']) ?? (playerArgs !== null ? asObj(playerArgs['dimension']) : null);
      let appW: number | undefined = cardGoto === 'vertical_av' ? 720 : undefined;
      let appH: number | undefined = cardGoto === 'vertical_av' ? 1280 : undefined;
      if (appDim !== null) {
        const aw: number = asNum(appDim['width']);
        const ah: number = asNum(appDim['height']);
        const rot: number = asNum(appDim['rotate']);
        if (aw > 0 && ah > 0) {
          const swapApp: boolean = rot === 1 || rot === 90 || rot === 270;
          appW = swapApp ? ah : aw;
          appH = swapApp ? aw : ah;
        }
      } else {
        const uriStr: string = asStr(obj['uri']);
        if (uriStr !== '') {
          const wm: RegExpMatchArray | null = uriStr.match(/[?&]player_width=(\d+)/);
          const hm: RegExpMatchArray | null = uriStr.match(/[?&]player_height=(\d+)/);
          if (wm !== null && hm !== null) {
            const uw: number = Number(wm[1]);
            const uh: number = Number(hm[1]);
            const rm: RegExpMatchArray | null = uriStr.match(/[?&]player_rotate=(\d+)/);
            const urot: number = rm !== null ? Number(rm[1]) : 0;
            if (Number.isFinite(uw) && Number.isFinite(uh) && uw > 0 && uh > 0) {
              const swapUri: boolean = urot === 1 || urot === 90 || urot === 270;
              appW = swapUri ? uh : uw;
              appH = swapUri ? uw : uh;
            }
          }
        }
      }
      const avatarObj: Record<string, Object> | null = asObj(obj['avatar']);
      const rawAppFace: string = avatarObj !== null
        ? asStr(avatarObj['cover'] ?? avatarObj['face'])
        : asStr(obj['up_face'] ?? (args !== null ? args['up_face'] : ''));
      const appNotice: ContentNoticeInfo = AiContentLabel.extractFromVideoRaw(obj);
      if (bvid !== '' && appNotice.msg !== '') {
        AiContentLabel.rememberVideoNotice(bvid, appNotice.msg, appNotice.link);
      }
      const cachedAppNotice: ContentNoticeInfo | null = (appNotice.msg === '' && bvid !== '')
        ? AiContentLabel.getCachedVideoNotice(bvid)
        : null;
      const effAppMsg: string = appNotice.msg !== '' ? appNotice.msg : (cachedAppNotice !== null ? cachedAppNotice.msg : '');
      const effAppLink: string = appNotice.link !== '' ? appNotice.link : (cachedAppNotice !== null ? cachedAppNotice.link : '');
      out.push({
        id: 'app_' + aid + '_' + freshIdx + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: cid,
        title: Format.stripHtml(asStr(obj['title'])),
        cover: Format.imgUrl(asStr(obj['cover']), 640),
        ownerName: args !== null ? asStr(args['up_name']) : asStr(obj['desc']),
        ownerMid: args !== null ? asNum(args['up_id']) : 0,
        ownerFace: Format.imgUrl(rawAppFace, 100),
        viewCount: extractAppFeedViewCount(obj, appStat, playerArgs),
        danmakuCount: appDanmaku,
        likeCount: appLike,
        replyCount: appReply,
        favoriteCount: appFavorite,
        duration: parseDurationText(durTxt),
        pubdate: VideoPubdateCache.resolve(extractAppFeedPubdate(obj, args, playerArgs), aid),
        tname: args !== null ? asStr(args['tname']) : '',
        badgeText: appFollowExt.cleanBadgeText,
        isLive: false,
        roomId: 0,
        progressSec: 0,
        width: appW,
        height: appH,
        isChargeOnly: isChargeApp,
        tid: args !== null && asNum(args['tid']) > 0 ? asNum(args['tid']) : undefined,
        trackId: asStr(obj['track_id']) !== '' ? asStr(obj['track_id']) : undefined,
        argueMsg: effAppMsg !== '' ? effAppMsg : undefined,
        argueLink: effAppLink !== '' ? effAppLink : undefined,
        isAigc: AiContentLabel.isAiNotice(effAppMsg) ? true : undefined,
        isFollowed: appFollowExt.explicitFollowed
      });
    }
    advanceAppFeedCursor(cursor, bounds, isRefresh, out.length > 0);
    if (allowStagnantRecovery && shouldRecoverStagnantAppLoadMoreCursor(prevBottomIdx, bounds.lastIdx, out.length, isRefresh)) {
      // 下行 pull=false 游标触底或停滞（返回 0 视频或最小 idx 未减小）时，重置停滞底游标并切换上行拉取新鲜推荐，杜绝加载更多卡死原地
      DiagLog.record('RCMD', 'app_bottom_cursor_stagnant prev=' + String(prevBottomIdx) + ' last=' + String(bounds.lastIdx));
      cursor.bottomIdx = 0;
      if (out.length === 0) {
        return await BiliFeedApi.fetchAppRecommendRaw(freshIdx + 1, guestOnly, true, cursor, false);
      }
    }
    if (out.length > 0) {
      const hf = PrefsStore.settings().homeFilter;
      if (hf.enabled && hf.maxPubAgeDays > 0) {
        await BiliFeedApi.hydrateMissingPubdatesBounded(out, 600);
      }
      BiliFeedApi.rememberShownItems(out);
      if (wantsAuth) {
        const authTag: string = BiliFeedApi.currentAuthIdentity();
        const posMids: number[] = [];
        for (let i = 0; i < out.length; i++) {
          if (out[i].isFollowed === true && out[i].ownerMid > 0) {
            posMids.push(out[i].ownerMid);
          }
        }
        if (posMids.length > 0) {
          FollowedUpLabel.rememberFollowedMids(authTag, posMids, false);
          PrefsStore.saveFollowedMids(posMids, authTag);
        }
      }
    }
    return out;
  }

  private static async fetchWebRecommendRaw(
    freshIdx: number,
    ps: number,
    guestOnly: boolean,
    isRefresh: boolean = false
  ): Promise<FeedResult> {
    const extra: Record<string, string> | undefined = guestOnly ? { '__guest__': '1' } : undefined;
    const safePs: number = Math.max(12, Math.min(30, ps));
    const hourBucket: number = Math.floor(Date.now() / (60 * 60 * 1000));
    if (hourBucket !== BiliFeedApi.webFreshHourBucket) {
      BiliFeedApi.webFreshHourBucket = hourBucket;
      BiliFeedApi.webFreshIdx1h = 0;
    }
    // 解除 1..20 过小回卷上限与每次刷新重置 fetch_row=1/fresh_type=3，保持单调递增游标以防服务端反复回推同窗视频
    BiliFeedApi.webFreshIdx1h = BiliFeedApi.webFreshIdx1h >= 9999 ? 1 : (BiliFeedApi.webFreshIdx1h + 1);
    BiliFeedApi.webSessionBrush = BiliFeedApi.webSessionBrush >= 9999 ? 1 : (BiliFeedApi.webSessionBrush + 1);
    const fetchRowNow: number = BiliFeedApi.webFetchRow;
    BiliFeedApi.webFetchRow = fetchRowNow >= 9999 ? 1 : (fetchRowNow + 3);
    if (BiliFeedApi.webUniqId === '') {
      BiliFeedApi.webUniqId = generateWebRcmdUniqId();
    }

    const buildReqParams = (cleanBaseline: boolean = false, omitShowlist: boolean = false): Record<string, string> => {
      const freshTypeVal: string = cleanBaseline
        ? '3'
        : resolveWebRcmdFreshType(isRefresh, BiliFeedApi.webFeedStarted);
      const p: Record<string, string> = {
        'web_location': '1430650',
        'y_num': '5',
        'fresh_type': freshTypeVal,
        'feed_version': 'V8',
        'fresh_idx_1h': String(cleanBaseline ? 1 : BiliFeedApi.webFreshIdx1h),
        'fetch_row': String(cleanBaseline ? 1 : fetchRowNow),
        'fresh_idx': String(cleanBaseline ? 1 : BiliFeedApi.webSessionBrush),
        'brush': String(cleanBaseline ? 1 : BiliFeedApi.webSessionBrush),
        'homepage_ver': '1',
        'version': '1',
        'uniq_id': BiliFeedApi.webUniqId,
        'ps': String(safePs)
      };
      if (!cleanBaseline && !omitShowlist) {
        const showlist: string = buildWebLastShowlist(BiliFeedApi.recentShownAids, BiliFeedApi.recentWatchedAids);
        if (showlist !== '') {
          p['last_showlist'] = showlist;
        }
      }
      return p;
    };

    const wantsAuth: boolean = !guestOnly && BiliHttp.hasLoginCookie();
    let res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/index/top/feed/rcmd',
      buildReqParams(false),
      extra
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载推荐失败' };
    }
    let data: Record<string, Object> | null = asObj(res.raw['data']);
    let respMid: number = data !== null ? asNum(data['mid']) : 0;

    // 关键自愈：登录态下若 Web 推荐接口返回 code=0 但 data.mid=0（常见于跨日 WBI 签名过期或风控静默退化游客热门），
    // 刷新 WBI 密钥与 buvid 后重试一次；加载更多（!isRefresh）保持当前分页游标仅去掉 last_showlist，
    // 且仅当重试真实恢复登录态或原响应无数据时才覆盖原响应，防止把新一页内容覆写成第 1 页重复卡
    if (wantsAuth && respMid <= 0) {
      DiagLog.record('RCMD', 'web_mid0_retry cookieMid=' + String(BiliHttp.cookieMid()));
      const origRawList = data !== null ? data['item'] : undefined;
      const origRawCount: number = Array.isArray(origRawList) ? origRawList.length : 0;
      await BiliHttp.ensureBuvid();
      await BiliHttp.getWbiMixinKey(true);
      const retryParams: Record<string, string> = isRefresh ? buildReqParams(true, true) : buildReqParams(false, true);
      const retryRes: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/web-interface/wbi/index/top/feed/rcmd',
        retryParams,
        extra
      );
      const retryData: Record<string, Object> | null = (retryRes.ok && retryRes.raw !== null)
        ? asObj(retryRes.raw['data'])
        : null;
      const retryMid: number = retryData !== null ? asNum(retryData['mid']) : 0;
      const retryRawList = retryData !== null ? retryData['item'] : undefined;
      const retryRawCount: number = Array.isArray(retryRawList) ? retryRawList.length : 0;
      if (shouldAdoptWebMid0RetryResponse(origRawCount, retryRes.ok && retryRes.raw !== null, retryMid, retryRawCount)) {
        res = retryRes;
        data = retryData;
        respMid = retryMid;
      }
    }

    const degradedToGuest: boolean = wantsAuth && respMid <= 0;
    if (degradedToGuest) {
      DiagLog.record('RCMD', 'web_mid0_degraded cookieMid=' + String(BiliHttp.cookieMid()));
    } else if (wantsAuth && respMid > 0 && BiliHttp.cookieMid() !== Math.floor(respMid)) {
      BiliHttp.setCookiePair('DedeUserID', String(Math.floor(respMid)));
    }

    const rawList = data !== null ? data['item'] : undefined;
    const out: VideoCardItem[] = [];
    if (Array.isArray(rawList)) {
      for (let i = 0; i < rawList.length; i++) {
        const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
        if (obj === null) {
          continue;
        }
        const go: string = asStr(obj['goto']);
        if (go !== '' && go !== 'av' && go !== 'vertical_av') {
          continue;
        }
        const item: VideoCardItem | null = parseStandardVideo(obj, 'rcmd_' + freshIdx, i);
        if (item !== null) {
          out.push(item);
        }
      }
    }
    if (out.length > 0) {
      BiliFeedApi.rememberShownItems(out);
    }
    if (!degradedToGuest && out.length > 0) {
      BiliFeedApi.webFeedStarted = true;
      if (wantsAuth) {
        const authTag: string = BiliFeedApi.currentAuthIdentity();
        const posMids: number[] = [];
        for (let i = 0; i < out.length; i++) {
          if (out[i].isFollowed === true && out[i].ownerMid > 0) {
            posMids.push(out[i].ownerMid);
          }
        }
        if (posMids.length > 0) {
          FollowedUpLabel.rememberFollowedMids(authTag, posMids, false);
          PrefsStore.saveFollowedMids(posMids, authTag);
        }
        DiagLog.record('RCMD', 'web_follow_parsed total=' + String(out.length) + ' followed=' + String(posMids.length));
      }
    }
    return { items: out, error: '', degradedToGuest: degradedToGuest };
  }

  private static async fetchRecommendSinglePass(
    freshIdx: number,
    ps: number,
    mode: string,
    guestOnly: boolean,
    isRefresh: boolean = false
  ): Promise<FeedResult> {
    let rawItems: VideoCardItem[] = [];
    let webErr: string = '';
    let degraded: boolean = false;

    if (mode === 'merge') {
      // PiliNara App + Web 混合推荐流：并发拉取并按 BV 去重交错呈现
      const pair = await Promise.all([
        BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly, isRefresh),
        BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly, isRefresh)
      ]);
      const appList: VideoCardItem[] = pair[0];
      const webRes: FeedResult = pair[1];
      const webList: VideoCardItem[] = (appList.length > 0 && webRes.degradedToGuest === true) ? [] : webRes.items;
      webErr = webRes.error;
      degraded = appList.length === 0 && webRes.degradedToGuest === true;
      const byKey: Map<string, VideoCardItem> = new Map<string, VideoCardItem>();
      const maxLen: number = Math.max(appList.length, webList.length);
      for (let i = 0; i < maxLen; i++) {
        if (i < webList.length) {
          const w: VideoCardItem = webList[i];
          const wk: string = w.bvid !== '' ? w.bvid : String(w.aid);
          const existingW: VideoCardItem | undefined = byKey.get(wk);
          if (existingW === undefined) {
            byKey.set(wk, w);
            rawItems.push(w);
          } else {
            if (existingW.pubdate <= 0 && w.pubdate > 0) {
              existingW.pubdate = w.pubdate;
            }
            if (existingW.danmakuCount <= 0 && w.danmakuCount > 0) {
              existingW.danmakuCount = w.danmakuCount;
            }
            if (existingW.likeCount <= 0 && w.likeCount > 0) {
              existingW.likeCount = w.likeCount;
            }
          }
        }
        if (i < appList.length) {
          const a: VideoCardItem = appList[i];
          const ak: string = a.bvid !== '' ? a.bvid : String(a.aid);
          const existingA: VideoCardItem | undefined = byKey.get(ak);
          if (existingA === undefined) {
            byKey.set(ak, a);
            rawItems.push(a);
          } else {
            if (existingA.pubdate <= 0 && a.pubdate > 0) {
              existingA.pubdate = a.pubdate;
            }
            if (existingA.danmakuCount <= 0 && a.danmakuCount > 0) {
              existingA.danmakuCount = a.danmakuCount;
            }
            if (existingA.likeCount <= 0 && a.likeCount > 0) {
              existingA.likeCount = a.likeCount;
            }
          }
        }
      }
    } else if (mode === 'app') {
      rawItems = await BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly, isRefresh);
      if (rawItems.length === 0) {
        const fallbackRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly, isRefresh);
        rawItems = fallbackRes.items;
        webErr = fallbackRes.error;
        degraded = fallbackRes.degradedToGuest === true;
      }
    } else {
      const webRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly, isRefresh);
      if (webRes.items.length === 0) {
        // 默认 Web 推荐源遇风控（-352/412）/网络抖动/空列表时，对称回退 App 推荐源（登录态严格要求校验通过的 access_key）
        const appFallback: VideoCardItem[] = await BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly, isRefresh);
        if (appFallback.length > 0) {
          DiagLog.record('RCMD', 'web_empty_rescued_by_app items=' + String(appFallback.length));
          rawItems = appFallback;
          webErr = '';
          degraded = false;
        } else {
          rawItems = webRes.items;
          webErr = webRes.error;
          degraded = webRes.degradedToGuest === true;
        }
      } else if (webRes.degradedToGuest === true && !guestOnly && BiliHttp.hasLoginCookie()) {
        // Web 推荐流在重试后仍退化为 mid=0 时，尝试用已鉴权 App access_key 流兜底恢复个性化
        const appRescue: VideoCardItem[] = await BiliFeedApi.fetchAppRecommendRaw(freshIdx, false, isRefresh);
        if (appRescue.length > 0) {
          DiagLog.record('RCMD', 'web_mid0_rescued_by_app items=' + String(appRescue.length));
          rawItems = appRescue;
          degraded = false;
        } else {
          rawItems = webRes.items;
          webErr = webRes.error;
          degraded = true;
        }
      } else {
        rawItems = webRes.items;
        webErr = webRes.error;
        degraded = webRes.degradedToGuest === true;
      }
    }

    if (rawItems.length === 0 && webErr !== '') {
      return { items: [], error: webErr, degradedToGuest: degraded };
    }
    return { items: rawItems, error: '', degradedToGuest: degraded };
  }

  static async fetchRecommend(
    freshIdx: number,
    ps: number = 20,
    isRefresh: boolean = false,
    excludeKeys?: Set<string>,
    exactLimit: boolean = false
  ): Promise<FeedResult> {
    const cfg: AppSettings = PrefsStore.settings();
    const guestOnly: boolean = cfg.guestRcmdMode;
    const mode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
    const safePs: number = Number.isFinite(ps) ? Math.floor(ps) : 20;
    const targetCount: number = exactLimit
      ? Math.max(2, Math.min(30, safePs))
      : Math.max(20, Math.min(30, safePs));
    const maxRounds: number = mode === 'merge' ? 4 : 5;
    const authId: string = BiliFeedApi.currentAuthIdentity();
    if (!guestOnly && BiliHttp.hasLoginCookie()) {
      await WatchProgressSync.syncCloudHistoryForDedupBounded(450);
    } else {
      WatchProgressSync.syncCloudHistoryForDedup();
    }
    const recentImpression: Set<string> = PrefsStore.getRecentSeenKeys('rcmd', authId);
    const watchedKeys: Set<string> = PrefsStore.getWatchedKeys(authId);

    const collected: VideoCardItem[] = [];
    const seenKeys: Set<string> = new Set<string>();
    const reImpressionPool: VideoCardItem[] = [];
    const reImpressionKeys: Set<string> = new Set<string>();
    const watchedPool: VideoCardItem[] = [];
    const watchedPoolKeys: Set<string> = new Set<string>();
    const minNeeded: number = Math.min(8, targetCount);
    let lastErr: string = '';
    let hasPersonalizedRound: boolean = false;
    let sawDegradedRound: boolean = false;
    let degradedRounds: number = 0;
    let emptyFreshStreak: number = 0;

    const ingestPassItems = async (passRes: FeedResult): Promise<RcmdPartitionResult<VideoCardItem>> => {
      if (passRes.degradedToGuest === true) {
        sawDegradedRound = true;
        degradedRounds += 1;
      } else {
        hasPersonalizedRound = true;
      }
      // 仅在首页筛选配置了「仅看/屏蔽视频标签」时按需补全标签（有界等待 + 内存缓存，失败放行不误杀）
      await VideoTagHydrator.hydrateForFilter(passRes.items, 'rcmd', 1800);
      const filteredPass: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(passRes.items, 'rcmd');
      const parted: RcmdPartitionResult<VideoCardItem> = partitionRcmdCandidates<VideoCardItem>(
        filteredPass,
        (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it),
        excludeKeys,
        watchedKeys,
        recentImpression,
        seenKeys,
        reImpressionKeys,
        watchedPoolKeys
      );
      for (let i = 0; i < parted.fresh.length; i++) {
        collected.push(parted.fresh[i]);
      }
      for (let i = 0; i < parted.reImpression.length; i++) {
        reImpressionPool.push(parted.reImpression[i]);
      }
      for (let i = 0; i < parted.watched.length; i++) {
        watchedPool.push(parted.watched[i]);
      }
      return parted;
    };

    for (let round = 0; round < maxRounds && collected.length < targetCount; round++) {
      const batchIdx: number = freshIdx + round;
      const passRes: FeedResult = await BiliFeedApi.fetchRecommendSinglePass(
        batchIdx,
        targetCount,
        mode,
        guestOnly,
        isRefresh && round === 0
      );
      if (passRes.items.length === 0) {
        if (passRes.error !== '') {
          lastErr = passRes.error;
        }
        break;
      }
      const parted: RcmdPartitionResult<VideoCardItem> = await ingestPassItems(passRes);
      if (parted.fresh.length === 0) {
        emptyFreshStreak += 1;
      } else {
        emptyFreshStreak = 0;
      }
      if (!shouldContinueRcmdLoop({
        round: round,
        maxRounds: maxRounds,
        collectedCount: collected.length,
        targetCount: targetCount,
        minNeeded: minNeeded,
        emptyFreshStreak: emptyFreshStreak,
        sawDegradedRound: sawDegradedRound,
        hasPersonalizedRound: hasPersonalizedRound,
        degradedRounds: degradedRounds
      })) {
        break;
      }
    }

    // 主源多轮后仍 0 有效新条与 0 曝光回补时，尝试跨源补拉一次（web <-> app），打破单源风控/高重复僵局
    const altMode: 'app' | 'web' | '' = resolveRcmdFallbackSource(mode, collected.length, reImpressionPool.length);
    if (altMode !== '') {
      const altRes: FeedResult = await BiliFeedApi.fetchRecommendSinglePass(
        freshIdx + maxRounds,
        targetCount,
        altMode,
        guestOnly,
        false
      );
      if (altRes.items.length > 0) {
        await ingestPassItems(altRes);
      } else if (altRes.error !== '' && lastErr === '') {
        lastErr = altRes.error;
      }
    }

    // 两级去重回补：仅用「曾滑过未点开（reImpression）」按最早曝光优先补齐，绝不把「已看过（watched）」混入非空推荐列表
    const capAfterFallback: number = Math.min(targetCount, 12);
    const backfilled: VideoCardItem[] = selectRcmdBackfill<VideoCardItem>(
      collected.length,
      minNeeded,
      capAfterFallback,
      reImpressionPool,
      watchedPool,
      (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it),
      seenKeys,
      (k: string) => PrefsStore.getCombinedSeenTimestamp(authId, k),
      6
    );
    for (let i = 0; i < backfilled.length; i++) {
      collected.push(backfilled[i]);
    }

    const allDegraded: boolean = sawDegradedRound && !hasPersonalizedRound;
    if (collected.length === 0 && lastErr !== '') {
      return { items: [], error: lastErr, degradedToGuest: allDegraded };
    }

    let filtered: VideoCardItem[] = exactLimit
      ? (collected.length > targetCount ? collected.slice(0, targetCount) : collected)
      : (collected.length > targetCount + 4 ? collected.slice(0, targetCount) : collected);

    // 若开启「推荐参考搜索历史」，将与近期搜索词相关的视频优先前置展示
    if (cfg.rcmdUseSearchHistory && filtered.length > 2) {
      const hist: string[] = PrefsStore.loadSearchHistory().slice(0, 6);
      if (hist.length > 0) {
        const boosted: VideoCardItem[] = [];
        const rest: VideoCardItem[] = [];
        for (let i = 0; i < filtered.length; i++) {
          const low: string = (filtered[i].title + ' ' + filtered[i].tname + ' ' + filtered[i].ownerName).toLowerCase();
          let hit: boolean = false;
          for (let j = 0; j < hist.length; j++) {
            const k: string = hist[j].trim().toLowerCase();
            if (k.length >= 2 && low.indexOf(k) >= 0) {
              hit = true;
              break;
            }
          }
          if (hit) {
            boosted.push(filtered[i]);
          } else {
            rest.push(filtered[i]);
          }
        }
        filtered = boosted.concat(rest);
      }
    }

    if (filtered.length > 0) {
      const hydrationTasks: Array<Promise<void>> = [];
      const needFollowSync: boolean = !guestOnly && !allDegraded && BiliHttp.hasLoginCookie();
      if (needFollowSync) {
        if (!FollowedUpLabel.isHydratedFor(authId)) {
          FollowedUpLabel.hydrateFromStoredMids(authId, PrefsStore.loadFollowedMids(authId));
        }
        // App / 混合推荐流中未携带服务端关注字段的卡片：在渲染与写入预缓存池前做一次有界批量校验，消除首帧漏标
        const unknownFollowItems: VideoCardItem[] = [];
        for (let i = 0; i < filtered.length; i++) {
          if (!filtered[i].isLive && filtered[i].ownerMid > 0 && filtered[i].isFollowed === undefined) {
            unknownFollowItems.push(filtered[i]);
          }
        }
        if (unknownFollowItems.length > 0) {
          const needMids: number[] = FollowedUpLabel.collectUnverifiedMids(authId, unknownFollowItems);
          if (needMids.length > 0) {
            hydrationTasks.push((async (): Promise<void> => {
              let timerId: number = -1;
              const timeoutTask: Promise<void> = new Promise<void>((resolve: () => void) => {
                timerId = setTimeout(() => {
                  timerId = -1;
                  resolve();
                }, 450);
              });
              await Promise.race([
                BiliUpSpaceApi.syncBatchFollowStates(needMids).then(() => {}).catch(() => {}),
                timeoutTask
              ]);
              if (timerId >= 0) {
                clearTimeout(timerId);
              }
            })());
          }
        }
      }

      // App / 混合 / Web 降级推荐流服务端不下发 pubdate：与关注校验并行做一次有界批量补全（单请求约 55ms），
      // 确保卡片在首帧上屏及写入预缓存池/冷启动快照前即具备真实发布时间，登录态与游客模式均生效
      VideoPubdateCache.applyCachedPubdates(filtered);
      if (VideoPubdateCache.collectMissingAids(filtered, 60).length > 0) {
        hydrationTasks.push(BiliFeedApi.hydrateMissingPubdatesBounded(filtered, 750));
      }

      if (hydrationTasks.length > 0) {
        await Promise.all(hydrationTasks);
      }

      if (needFollowSync) {
        for (let i = 0; i < filtered.length; i++) {
          if (!filtered[i].isLive && filtered[i].ownerMid > 0) {
            const cachedRel: boolean | undefined = FollowedUpLabel.getCachedState(authId, filtered[i].ownerMid);
            if (cachedRel !== undefined) {
              filtered[i].isFollowed = cachedRel;
            }
          }
        }
      }
      VideoPubdateCache.applyCachedPubdates(filtered);
    }

    return { items: filtered, error: '', degradedToGuest: allDegraded };
  }

  /** 向 B 站推荐系统静默上报「不感兴趣」负反馈（登录且非游客模式下尽力上报，不影响本地即时隐藏） */
  static async submitFeedDislike(item: VideoCardItem, reasonId: number = 1): Promise<boolean> {
    if (item.isLive || item.aid <= 0) {
      return false;
    }
    if (!BiliHttp.hasLoginCookie() || PrefsStore.settings().guestRcmdMode) {
      return false;
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const isPortrait: boolean = item.width !== undefined && item.height !== undefined &&
      item.width > 0 && item.height > item.width * 1.05;
    const form: Record<string, string> = {
      'id': String(item.aid),
      'goto': isPortrait ? 'vertical_av' : 'av',
      'reason_id': String(reasonId > 0 ? reasonId : 1),
      'mid': item.ownerMid > 0 ? String(item.ownerMid) : '0',
      'rid': item.tid !== undefined && item.tid > 0 ? String(item.tid) : '0',
      'tag_id': '0',
      'csrf': csrf
    };
    if (item.trackId !== undefined && item.trackId !== '') {
      form['track_id'] = item.trackId;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/feedback/dislike',
      form,
      undefined,
      { 'origin': 'https://www.bilibili.com', 'referer': 'https://www.bilibili.com/' }
    );
    return res.ok;
  }

  private static storyFreshIdx: number = 0;
  private static storyWebFreshIdx: number = 0;

  private static applyRecommendPostFilters(rawItems: VideoCardItem[], cfg: AppSettings): VideoCardItem[] {
    let filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(rawItems, 'rcmd');
    if (cfg.rcmdUseSearchHistory && filtered.length > 2) {
      const hist: string[] = PrefsStore.loadSearchHistory().slice(0, 6);
      if (hist.length > 0) {
        const boosted: VideoCardItem[] = [];
        const rest: VideoCardItem[] = [];
        for (let i = 0; i < filtered.length; i++) {
          const low: string = (filtered[i].title + ' ' + filtered[i].tname + ' ' + filtered[i].ownerName).toLowerCase();
          let hit: boolean = false;
          for (let j = 0; j < hist.length; j++) {
            const k: string = hist[j].trim().toLowerCase();
            if (k.length >= 2 && low.indexOf(k) >= 0) {
              hit = true;
              break;
            }
          }
          if (hit) {
            boosted.push(filtered[i]);
          } else {
            rest.push(filtered[i]);
          }
        }
        filtered = boosted.concat(rest);
      }
    }
    return filtered;
  }

  /** 解析原生 app.bilibili.com/x/v2/feed/index/story 与 relate/story 响应列表 */
  private static parseNativeStoryItems(raw: Record<string, Object> | null): VideoCardItem[] {
    const out: VideoCardItem[] = [];
    if (raw === null) {
      return out;
    }
    const rawData: Object | undefined = raw['data'];
    const data: Record<string, Object> | null = asObj(rawData);
    const list: Object | undefined = data !== null ? data['items'] : (Array.isArray(rawData) ? rawData : undefined);
    if (!Array.isArray(list)) {
      return out;
    }
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const cardGoto: string = asStr(obj['card_goto']);
      if (cardGoto !== '' && cardGoto !== 'vertical_av' && cardGoto !== 'av') {
        continue;
      }
      const playerArgs: Record<string, Object> | null = asObj(obj['player_args']);
      const owner: Record<string, Object> | null = asObj(obj['owner']);
      const stat: Record<string, Object> | null = asObj(obj['stat']);
      const dim: Record<string, Object> | null = asObj(obj['dimension']) ?? (playerArgs !== null ? asObj(playerArgs['dimension']) : null);
      const rawBv: string = asStr(obj['bvid']) !== ''
        ? asStr(obj['bvid'])
        : (playerArgs !== null ? asStr(playerArgs['bvid']) : '');
      let aid: number = playerArgs !== null ? asNum(playerArgs['aid']) : 0;
      if (aid <= 0) {
        aid = asNum(obj['aid']);
      }
      if (aid <= 0) {
        aid = asNum(obj['param']);
      }
      if (aid <= 0 && rawBv !== '') {
        aid = bvToAv(rawBv);
      }
      let cid: number = playerArgs !== null ? asNum(playerArgs['cid']) : 0;
      if (cid <= 0) {
        cid = asNum(obj['cid']);
      }
      const bvid: string = rawBv !== '' ? rawBv : (aid > 0 ? avToBv(aid) : '');
      if (bvid === '' && aid <= 0) {
        continue;
      }
      let dimW: number = dim !== null ? asNum(dim['width']) : 1080;
      let dimH: number = dim !== null ? asNum(dim['height']) : 1920;
      const rot: number = dim !== null ? asNum(dim['rotate']) : 0;
      if ((rot === 1 || rot === 90 || rot === 270) && dimW > 0 && dimH > 0) {
        const tmp: number = dimW;
        dimW = dimH;
        dimH = tmp;
      }
      const rightsObj: Record<string, Object> | null = asObj(obj['rights']);
      const is360Story: boolean =
        (rightsObj !== null && (rightsObj['is_360'] === true || asNum(rightsObj['is_360']) === 1)) ||
        obj['is_360'] === true ||
        asNum(obj['is_360']) === 1;
      const storyNotice: ContentNoticeInfo = AiContentLabel.extractFromVideoRaw(obj);
      if (bvid !== '' && storyNotice.msg !== '') {
        AiContentLabel.rememberVideoNotice(bvid, storyNotice.msg, storyNotice.link);
      }
      const cachedStoryNotice: ContentNoticeInfo | null = (storyNotice.msg === '' && bvid !== '')
        ? AiContentLabel.getCachedVideoNotice(bvid)
        : null;
      const effStoryMsg: string = storyNotice.msg !== ''
        ? storyNotice.msg
        : (cachedStoryNotice !== null ? cachedStoryNotice.msg : '');
      const effStoryLink: string = storyNotice.link !== ''
        ? storyNotice.link
        : (cachedStoryNotice !== null ? cachedStoryNotice.link : '');
      const rawChargeStory: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (bvid !== '' && rawChargeStory) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const isChargeStory: boolean = rawChargeStory || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      const rawStoryTname: string = asStr(obj['tname']) !== '' ? asStr(obj['tname']) : asStr(obj['tname_v2']);
      const rawStoryTid: number = asNum(obj['tid']) > 0 ? asNum(obj['tid']) : asNum(obj['tid_v2']);
      const rawStoryReply: Object | undefined = pickRawOptionalStat(stat, playerArgs, obj, 'reply');
      const rawStoryFav: Object | undefined = pickRawOptionalStat(stat, playerArgs, obj, 'favorite', 'favorites');
      out.push({
        id: 'story_' + (bvid !== '' ? bvid : String(aid)) + '_' + Date.now() + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: cid,
        title: Format.stripHtml(asStr(obj['title'])),
        cover: Format.imgUrl(asStr(obj['cover'] !== undefined && obj['cover'] !== '' ? obj['cover'] : obj['ff_cover']), 720),
        ownerName: owner !== null ? asStr(owner['name']) : '',
        ownerMid: owner !== null ? asNum(owner['mid']) : 0,
        ownerFace: owner !== null && asStr(owner['face']) !== ''
          ? Format.imgUrl(asStr(owner['face']), 120)
          : Format.imgUrl(asStr(obj['up_face']), 120),
        viewCount: stat !== null ? asNum(stat['view']) : 0,
        danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
        likeCount: stat !== null ? asNum(stat['like']) : 0,
        replyCount: parseOptionalCount(rawStoryReply),
        favoriteCount: parseOptionalCount(rawStoryFav),
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['pubdate']),
        tname: rawStoryTname !== '' ? rawStoryTname : '竖屏',
        badgeText: 'Story',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        width: dimW,
        height: dimH,
        isChargeOnly: isChargeStory ? true : undefined,
        tid: rawStoryTid > 0 ? rawStoryTid : undefined,
        trackId: asStr(obj['track_id']) !== '' ? asStr(obj['track_id']) : undefined,
        is360: is360Story,
        argueMsg: effStoryMsg !== '' ? effStoryMsg : undefined,
        argueLink: effStoryLink !== '' ? effStoryLink : undefined,
        isAigc: AiContentLabel.isAiNotice(effStoryMsg) ? true : undefined
      });
    }
    return out;
  }

  private static async fetchNativeStoryRaw(
    displayId: number,
    anchorAid: number,
    anchorCid: number,
    anchorBvid: string,
    trackId: string,
    accessKey: string,
    mid: number,
    isInitialPull: boolean = false
  ): Promise<HttpJsonResult> {
    const baseParams: Record<string, string> = buildNativeStoryQueryParams({
      displayId: displayId,
      isInitialPull: isInitialPull,
      anchorAid: anchorAid,
      anchorCid: anchorCid,
      anchorBvid: anchorBvid,
      trackId: trackId,
      accessKey: accessKey,
      statistics: LIVE_APP_STATISTICS,
      ps: 10
    });
    const signed: Record<string, string> = signLiveAppParams(baseParams);
    const headers: Record<string, string> = buildAppFeedHeaders(accessKey, mid, BiliFeedApi.ensureStorySessionId());
    return await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/feed/index/story',
      signed,
      headers
    );
  }

  /** 拉取原生竖屏关联扩充流 `/x/v2/feed/index/relate/story`（单批至多 20 条原生 `vertical_av` 推荐） */
  private static async fetchNativeStoryRelateBatch(
    anchorAid: number,
    displayId: number,
    accessKey: string,
    expectedMid: number,
    cfg: AppSettings,
    hardExclude?: Set<string>,
    softExclude?: Set<string>
  ): Promise<StoryBatchOutcome> {
    if (anchorAid <= 0) {
      return { fresh: [], stale: [] };
    }
    const baseParams: Record<string, string> = buildNativeStoryRelateParams({
      anchorAid: anchorAid,
      displayId: displayId,
      accessKey: accessKey,
      statistics: LIVE_APP_STATISTICS
    });
    const signed: Record<string, string> = signLiveAppParams(baseParams);
    const headers: Record<string, string> = buildAppFeedHeaders(accessKey, expectedMid, BiliFeedApi.ensureStorySessionId());
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/feed/index/relate/story',
      signed,
      headers
    );
    if (!res.ok || res.raw === null) {
      return { fresh: [], stale: [] };
    }
    if (accessKey !== '' && expectedMid > 0 &&
      classifyStoryResponseDegradation(res.raw, expectedMid) === 'guest_auth_degraded') {
      return { fresh: [], stale: [], degraded: true };
    }
    const rawParsed: VideoCardItem[] = BiliFeedApi.parseNativeStoryItems(res.raw);
    if (rawParsed.length === 0) {
      return { fresh: [], stale: [] };
    }
    BiliFeedApi.storyLastFetchAtMs = Date.now();
    const relTrack: string = extractStoryBatchTrackId(rawParsed);
    if (relTrack !== '') {
      BiliFeedApi.storyLastTrackId = relTrack;
    }
    let lastAid: number = 0;
    for (let i = rawParsed.length - 1; i >= 0; i--) {
      if (rawParsed[i].aid > 0) {
        lastAid = rawParsed[i].aid;
        break;
      }
    }
    if (lastAid > 0) {
      BiliFeedApi.storyLastSeedAid = lastAid;
    }
    const parsed: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(rawParsed, cfg);
    const fresh: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    const stale: VideoCardItem[] = [];
    const staleKeys: Set<string> = new Set<string>();
    for (let i = 0; i < parsed.length; i++) {
      const it: VideoCardItem = parsed[i];
      const k: string = BiliFeedApi.canonicalVideoKey(it);
      if (k === '' || seen.has(k) || (hardExclude !== undefined && hardExclude.has(k))) {
        continue;
      }
      if (softExclude !== undefined && softExclude.has(k)) {
        if (!staleKeys.has(k)) {
          staleKeys.add(k);
          stale.push(it);
        }
        continue;
      }
      seen.add(k);
      fresh.push(it);
    }
    if (fresh.length > 0) {
      BiliFeedApi.rememberShownItems(fresh);
    }
    return { fresh: fresh, stale: stale, lastTrackId: relTrack, lastAid: lastAid };
  }

  private static async fetchNativeStoryBatch(
    _startDisplayId: number,
    anchorAid: number,
    anchorCid: number,
    anchorBvid: string,
    anchorTrackId: string,
    accessKey: string,
    expectedMid: number,
    cfg: AppSettings,
    hardExclude?: Set<string>,
    softExclude?: Set<string>
  ): Promise<StoryBatchOutcome> {
    const collected: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    const softFallback: VideoCardItem[] = [];
    const softFallbackKeys: Set<string> = new Set<string>();
    let activeKey: string = accessKey;
    let currentTrackId: string = sanitizeStoryTrackId(
      anchorTrackId !== '' ? anchorTrackId : BiliFeedApi.storyLastTrackId
    );
    let lastAid: number = anchorAid > 0 ? anchorAid : BiliFeedApi.storyLastSeedAid;
    let emptyPassStreak: number = 0;
    const startedContinuingSession: boolean = BiliFeedApi.storyGlobalDisplaySeq > 0;
    let rotatedStaleSession: boolean = false;

    for (let pass = 0; pass < 6 && collected.length < 8; pass++) {
      // 带入口锚点连续两轮新视频偏少时，自动释放锚点切回常规个性化 Story 流，避免卡死在单一视频关联小池
      const dropSeedForExhaustion: boolean = anchorAid > 0 && pass >= 2 && collected.length < 3;
      const useAnchor: boolean = anchorAid > 0 && !dropSeedForExhaustion;
      // 跨短时重进延续单调递增 display_id（冷启/闲置超 15m/服务端过期才归零走 pull='1'），彻底消除每次重进拉回第 1 页重复旧条
      BiliFeedApi.storyGlobalDisplaySeq = BiliFeedApi.storyGlobalDisplaySeq >= 9999
        ? 1
        : (BiliFeedApi.storyGlobalDisplaySeq + 1);
      const idxNow: number = BiliFeedApi.storyGlobalDisplaySeq;
      const isInitPull: boolean = idxNow === 1;
      const reqAid: number = useAnchor ? anchorAid : 0;
      const reqCid: number = useAnchor ? anchorCid : 0;
      const reqBv: string = useAnchor ? anchorBvid : '';
      let res: HttpJsonResult = await BiliFeedApi.fetchNativeStoryRaw(
        idxNow,
        reqAid,
        reqCid,
        reqBv,
        currentTrackId,
        activeKey,
        expectedMid,
        isInitPull
      );
      const authError: boolean = !res.ok && (res.code === -101 || res.code === -663) && activeKey !== '';
      const degKind: StoryDegradationKind = (res.ok && activeKey !== '' && expectedMid > 0)
        ? classifyStoryResponseDegradation(res.raw, expectedMid)
        : 'ok';
      const guestDegraded: boolean = degKind === 'guest_auth_degraded';
      if (degKind === 'router_fallback') {
        // 服务端临时路由兜底（gateway_fallback_* 但无 mid=0）不代表 access_key 失效，仅清空降级 trackid 严禁作废登录凭据
        DiagLog.record('STORY', 'router_fallback_keep_ak pass=' + String(pass) + ' page=' + String(idxNow));
        currentTrackId = '';
        BiliFeedApi.storyLastTrackId = '';
      }
      if (authError || guestDegraded) {
        if (pass === 0) {
          const refreshedKey: string = await BiliAuthApi.ensureAppAccessKey(true);
          if (refreshedKey !== '' && refreshedKey !== activeKey) {
            activeKey = refreshedKey;
            res = await BiliFeedApi.fetchNativeStoryRaw(
              idxNow,
              reqAid,
              reqCid,
              reqBv,
              currentTrackId,
              activeKey,
              expectedMid,
              isInitPull
            );
            const retryDeg: StoryDegradationKind = (res.ok && res.raw !== null && expectedMid > 0)
              ? classifyStoryResponseDegradation(res.raw, expectedMid)
              : 'ok';
            const stillDegraded: boolean = !res.ok || retryDeg === 'guest_auth_degraded';
            if (stillDegraded) {
              BiliAuthApi.invalidateAppAccessKey(guestDegraded ? 'story_mid0_guest_retry' : 'story_auth_retry');
              return { fresh: [], stale: [], lastTrackId: currentTrackId, lastAid: lastAid };
            }
          } else {
            if (refreshedKey === '') {
              BiliAuthApi.invalidateAppAccessKey(guestDegraded ? 'story_mid0_guest' : 'story_auth_fail');
            }
            return { fresh: [], stale: [], lastTrackId: currentTrackId, lastAid: lastAid };
          }
        } else {
          if (guestDegraded) {
            BiliAuthApi.invalidateAppAccessKey('story_mid0_guest_p2');
          }
          break;
        }
      }
      if (!res.ok || res.raw === null) {
        if (!isInitPull && !rotatedStaleSession) {
          rotatedStaleSession = true;
          BiliFeedApi.storySessionId = generateAppSessionId();
          BiliFeedApi.storyGlobalDisplaySeq = 0;
          currentTrackId = '';
          BiliFeedApi.storyLastTrackId = '';
          continue;
        }
        break;
      }
      const rawParsed: VideoCardItem[] = BiliFeedApi.parseNativeStoryItems(res.raw);
      if (rawParsed.length === 0) {
        if (!isInitPull && !rotatedStaleSession) {
          rotatedStaleSession = true;
          BiliFeedApi.storySessionId = generateAppSessionId();
          BiliFeedApi.storyGlobalDisplaySeq = 0;
          currentTrackId = '';
          BiliFeedApi.storyLastTrackId = '';
          continue;
        }
        break;
      }
      BiliFeedApi.storyLastFetchAtMs = Date.now();
      const batchTrack: string = extractStoryBatchTrackId(rawParsed);
      if (batchTrack !== '') {
        currentTrackId = batchTrack;
        BiliFeedApi.storyLastTrackId = batchTrack;
      }
      for (let i = rawParsed.length - 1; i >= 0; i--) {
        if (rawParsed[i].aid > 0) {
          lastAid = rawParsed[i].aid;
          BiliFeedApi.storyLastSeedAid = lastAid;
          break;
        }
      }
      const parsed: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(rawParsed, cfg);
      let addedFresh: number = 0;
      let addedSoft: number = 0;
      for (let i = 0; i < parsed.length; i++) {
        const it: VideoCardItem = parsed[i];
        const k: string = BiliFeedApi.canonicalVideoKey(it);
        if (seen.has(k) || (hardExclude !== undefined && hardExclude.has(k))) {
          continue;
        }
        if (softExclude !== undefined && softExclude.has(k)) {
          if (!softFallbackKeys.has(k)) {
            softFallbackKeys.add(k);
            softFallback.push(it);
            addedSoft += 1;
          }
          continue;
        }
        seen.add(k);
        collected.push(it);
        addedFresh += 1;
      }
      if (addedFresh === 0) {
        emptyPassStreak += 1;
        if (startedContinuingSession && !rotatedStaleSession && collected.length === 0 && emptyPassStreak >= 2) {
          // 延续旧会话连续两轮全重复时，主动轮换 session_id 探测新窗口一次
          rotatedStaleSession = true;
          BiliFeedApi.storySessionId = generateAppSessionId();
          BiliFeedApi.storyGlobalDisplaySeq = 0;
          currentTrackId = '';
          BiliFeedApi.storyLastTrackId = '';
          emptyPassStreak = 0;
          continue;
        }
        if (addedSoft === 0 && emptyPassStreak >= 2 && !(anchorAid > 0 && pass === 1)) {
          break;
        }
      } else {
        emptyPassStreak = 0;
      }
    }

    if (collected.length > 0) {
      BiliFeedApi.rememberShownItems(collected);
    }
    return { fresh: collected, stale: softFallback, lastTrackId: currentTrackId, lastAid: lastAid };
  }

  /** 联合 Story 曝光表、首页推荐曝光表与 30 天已看总表（含本地历史、本地断点、云端历史）构建跨流去重集合 */
  private static buildStoryCombinedSeen(authId: string): Set<string> {
    const combined: Set<string> = PrefsStore.getRecentSeenKeys('story', authId);
    const rcmdSeen: Set<string> = PrefsStore.getRecentSeenKeys('rcmd', authId);
    rcmdSeen.forEach((k: string) => {
      combined.add(k);
    });
    const watchedKeys: Set<string> = PrefsStore.getWatchedKeys(authId);
    watchedKeys.forEach((wk: string) => {
      combined.add(wk);
    });
    return combined;
  }

  private static appendStaleCandidates(
    dst: VideoCardItem[],
    dstKeys: Set<string>,
    incoming: VideoCardItem[],
    excludeKeys?: Set<string>
  ): void {
    for (let i = 0; i < incoming.length; i++) {
      const it: VideoCardItem = incoming[i];
      const k: string = BiliFeedApi.canonicalVideoKey(it);
      if (k === '' || dstKeys.has(k) || (excludeKeys !== undefined && excludeKeys.has(k))) {
        continue;
      }
      dstKeys.add(k);
      dst.push(it);
    }
  }

  /** 全源均无任何新视频时的极端保底：委托纯函数严格执行 6h 冷却并阻止 30 天已看总表/历史以 ts===0 绕过冷却 */
  private static pickStoryStaleFallback(
    candidates: VideoCardItem[],
    authId: string,
    excludeKeys: Set<string> | undefined,
    maxCount: number
  ): VideoCardItem[] {
    if (candidates.length === 0) {
      return [];
    }
    const watchedBlockKeys: Set<string> = PrefsStore.getWatchedKeys(authId);
    const nowSec: number = Math.floor(Date.now() / 1000);
    return storySelectStaleFallback<VideoCardItem>(
      candidates,
      (it: VideoCardItem) => BiliFeedApi.canonicalVideoKey(it),
      (k: string) => PrefsStore.getCombinedSeenTimestamp(authId, k),
      watchedBlockKeys,
      excludeKeys,
      nowSec,
      STORY_STALE_COOLDOWN_SEC,
      maxCount
    );
  }

  private static async fetchStoryWebRcmdBatch(
    cfg: AppSettings,
    excludeKeys: Set<string> | undefined,
    combinedSeen: Set<string>
  ): Promise<StoryBatchOutcome> {
    const fresh: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    const stale: VideoCardItem[] = [];
    const staleKeys: Set<string> = new Set<string>();
    let sawDegraded: boolean = false;
    for (let round = 0; round < 3 && fresh.length < 12; round++) {
      BiliFeedApi.storyWebFreshIdx = BiliFeedApi.storyWebFreshIdx >= 9999 ? 1 : (BiliFeedApi.storyWebFreshIdx + 1);
      const webIdx: number = BiliFeedApi.storyWebFreshIdx;
      // Story 连续流永不传 isRefresh=true，避免重置 fetch_row=1/fresh_type=3 造成重复推荐
      const webRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(webIdx, 20, false, false);
      if (webRes.items.length === 0) {
        break;
      }
      if (webRes.degradedToGuest === true) {
        sawDegraded = true;
        break;
      }
      const filteredRound: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(webRes.items, cfg);
      let addedRound: number = 0;
      let staleRound: number = 0;
      for (let i = 0; i < filteredRound.length; i++) {
        const it: VideoCardItem = filteredRound[i];
        const k: string = BiliFeedApi.canonicalVideoKey(it);
        if (seen.has(k) || (excludeKeys !== undefined && excludeKeys.has(k))) {
          continue;
        }
        if (combinedSeen.has(k)) {
          if (!staleKeys.has(k)) {
            staleKeys.add(k);
            stale.push(it);
            staleRound += 1;
          }
          continue;
        }
        seen.add(k);
        fresh.push(it);
        addedRound += 1;
      }
      if (addedRound === 0 && staleRound === 0) {
        break;
      }
    }
    return { fresh: fresh, stale: stale, degraded: sawDegraded };
  }

  private static async fetchStoryAppRcmdBatch(
    displayId: number,
    cfg: AppSettings,
    excludeKeys: Set<string> | undefined,
    combinedSeen: Set<string>
  ): Promise<StoryBatchOutcome> {
    const fresh: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    const stale: VideoCardItem[] = [];
    const staleKeys: Set<string> = new Set<string>();
    for (let round = 0; round < 3 && fresh.length < 10; round++) {
      const appFeedRaw: VideoCardItem[] = await BiliFeedApi.fetchAppRecommendRaw(
        displayId + round,
        false,
        false,
        BiliFeedApi.storyAppCursor
      );
      if (appFeedRaw.length === 0) {
        break;
      }
      const appFiltered: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(appFeedRaw, cfg);
      let addedRound: number = 0;
      let staleRound: number = 0;
      for (let i = 0; i < appFiltered.length; i++) {
        const it: VideoCardItem = appFiltered[i];
        const k: string = BiliFeedApi.canonicalVideoKey(it);
        if (seen.has(k) || (excludeKeys !== undefined && excludeKeys.has(k))) {
          continue;
        }
        if (combinedSeen.has(k)) {
          if (!staleKeys.has(k)) {
            staleKeys.add(k);
            stale.push(it);
            staleRound += 1;
          }
          continue;
        }
        seen.add(k);
        fresh.push(it);
        addedRound += 1;
      }
      if (addedRound === 0 && staleRound === 0) {
        break;
      }
    }
    return { fresh: fresh, stale: stale };
  }

  /**
   * 拉取竖屏 Story 推荐流（严格强去重 + 遵循首页推荐源降级顺序 + 仅全源枯竭时 6h 冷却兜底）：
   * 1. 登录态优先使用经 oauth2/info 校验匹配的 Android App access_key 直连 /x/v2/feed/index/story，严禁把已看旧条混入新鲜批次；
   * 2. 原生流鉴权失效、降级或本轮 0 新条时，按用户设置的首页推荐源（App / Web / 混合）优先拉取，失败再自动跨源兜底；
   * 3. 游客模式或极端兜底使用签名原生 Story 流与首页推荐流，仅当全部源均无新条时按 6h 冷却释放最旧条防止白屏。
   */
  static async fetchStoryFeed(
    anchorAid: number = 0,
    anchorBvid: string = '',
    blendRelated: boolean = false,
    sessionPage: number = 0,
    excludeKeys?: Set<string>,
    anchorCid: number = 0,
    anchorTrackId: string = ''
  ): Promise<FeedResult> {
    const cfg: AppSettings = PrefsStore.settings();
    BiliFeedApi.storyFreshIdx = BiliFeedApi.storyFreshIdx >= 9999 ? 1 : (BiliFeedApi.storyFreshIdx + 1);
    const displayId: number = sessionPage > 0 ? sessionPage : BiliFeedApi.storyFreshIdx;
    const loggedIn: boolean = BiliHttp.hasLoginCookie() && !cfg.guestRcmdMode;
    const authId: string = BiliFeedApi.currentAuthIdentity();
    WatchProgressSync.syncCloudHistoryForDedup();
    const combinedSeen: Set<string> = BiliFeedApi.buildStoryCombinedSeen(authId);
    const allStale: VideoCardItem[] = [];
    const allStaleKeys: Set<string> = new Set<string>();

    // 1. 登录态优先走经真实验证的 Android App access_key 原生竖屏 Story 个性化流（回传 trackid 路由链 + 不误杀有效 access_key）
    if (loggedIn) {
      const accessKey: string = await BiliAuthApi.ensureAppAccessKey();
      const mid: number = BiliHttp.cookieMid();
      if (accessKey !== '' && mid > 0) {
        const nativeOut: StoryBatchOutcome = await BiliFeedApi.fetchNativeStoryBatch(
          displayId,
          anchorAid,
          anchorCid,
          anchorBvid,
          anchorTrackId,
          accessKey,
          mid,
          cfg,
          excludeKeys,
          combinedSeen
        );
        if (nativeOut.fresh.length >= 3) {
          DiagLog.record('STORY', 'source=app_story_auth fresh=' + String(nativeOut.fresh.length) + ' page=' + String(displayId) + ' aid=' + String(anchorAid));
          return {
            items: nativeOut.fresh,
            error: '',
            sourceLabel: '个性化原生竖屏流',
            degradedToGuest: false,
            freshCount: nativeOut.fresh.length
          };
        }
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, nativeOut.stale, excludeKeys);

        // 1.5 原生主竖屏流本轮新条不足 3 条时，接入官方原生竖屏关联扩充接口 `/x/v2/feed/index/relate/story`（单批至多 20 条原生竖屏视频）
        const relateSeedAid: number = anchorAid > 0
          ? anchorAid
          : ((nativeOut.lastAid !== undefined && nativeOut.lastAid > 0) ? nativeOut.lastAid : BiliFeedApi.storyLastSeedAid);
        if (relateSeedAid > 0) {
          const relateExclude: Set<string> = new Set<string>();
          if (excludeKeys !== undefined) {
            excludeKeys.forEach((k: string) => { relateExclude.add(k); });
          }
          for (let i = 0; i < nativeOut.fresh.length; i++) {
            relateExclude.add(BiliFeedApi.canonicalVideoKey(nativeOut.fresh[i]));
          }
          const relateOut: StoryBatchOutcome = await BiliFeedApi.fetchNativeStoryRelateBatch(
            relateSeedAid,
            displayId,
            accessKey,
            mid,
            cfg,
            relateExclude,
            combinedSeen
          );
          BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, relateOut.stale, excludeKeys);
          if (relateOut.fresh.length > 0) {
            const mergedNative: VideoCardItem[] = nativeOut.fresh.concat(relateOut.fresh);
            DiagLog.record(
              'STORY',
              'source=app_story_relate fresh=' + String(mergedNative.length) +
                ' main=' + String(nativeOut.fresh.length) +
                ' relate=' + String(relateOut.fresh.length) +
                ' seedAid=' + String(relateSeedAid)
            );
            return {
              items: mergedNative,
              error: '',
              sourceLabel: nativeOut.fresh.length > 0 ? '个性化原生竖屏流' : '个性化竖屏关联流',
              degradedToGuest: false,
              freshCount: mergedNative.length
            };
          }
        }
        if (nativeOut.fresh.length > 0) {
          DiagLog.record('STORY', 'source=app_story_auth fresh=' + String(nativeOut.fresh.length) + ' page=' + String(displayId) + ' aid=' + String(anchorAid));
          return {
            items: nativeOut.fresh,
            error: '',
            sourceLabel: '个性化原生竖屏流',
            degradedToGuest: false,
            freshCount: nativeOut.fresh.length
          };
        }
      }

      // 2. 原生 Story 无可用新条时：按「首页推荐源（rcmdSourceMode）」编排 App/Web 个性化降级顺序，失败再跨源兜底
      const rcmdMode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
      let personalizedBase: VideoCardItem[] = [];
      let personalizedSourceLabel: string = '';
      let personalizedLogTag: string = '';
      let webSawDegraded: boolean = false;

      if (rcmdMode === 'merge') {
        const pair: StoryBatchOutcome[] = await Promise.all([
          BiliFeedApi.fetchStoryAppRcmdBatch(displayId, cfg, excludeKeys, combinedSeen),
          BiliFeedApi.fetchStoryWebRcmdBatch(cfg, excludeKeys, combinedSeen)
        ]);
        const appOut: StoryBatchOutcome = pair[0];
        const webOut: StoryBatchOutcome = pair[1];
        webSawDegraded = webOut.degraded === true;
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, appOut.stale, excludeKeys);
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, webOut.stale, excludeKeys);
        const mergedFresh: VideoCardItem[] = [];
        const seenMerge: Set<string> = new Set<string>();
        const maxLen: number = Math.max(appOut.fresh.length, webOut.fresh.length);
        for (let i = 0; i < maxLen; i++) {
          if (i < appOut.fresh.length) {
            const ak: string = BiliFeedApi.canonicalVideoKey(appOut.fresh[i]);
            if (!seenMerge.has(ak)) {
              seenMerge.add(ak);
              mergedFresh.push(appOut.fresh[i]);
            }
          }
          if (i < webOut.fresh.length) {
            const wk: string = BiliFeedApi.canonicalVideoKey(webOut.fresh[i]);
            if (!seenMerge.has(wk)) {
              seenMerge.add(wk);
              mergedFresh.push(webOut.fresh[i]);
            }
          }
        }
        if (mergedFresh.length > 0) {
          personalizedBase = mergedFresh;
          personalizedSourceLabel = (appOut.fresh.length > 0 && webOut.fresh.length > 0)
            ? '个性化混合推荐流'
            : (appOut.fresh.length > 0 ? '个性化 App 推荐流' : '个性化 Web 推荐流');
          personalizedLogTag = 'merge_rcmd_auth';
        }
      } else if (rcmdMode === 'app') {
        const appOut: StoryBatchOutcome = await BiliFeedApi.fetchStoryAppRcmdBatch(displayId, cfg, excludeKeys, combinedSeen);
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, appOut.stale, excludeKeys);
        if (appOut.fresh.length > 0) {
          personalizedBase = appOut.fresh;
          personalizedSourceLabel = '个性化 App 推荐流';
          personalizedLogTag = 'app_rcmd_auth';
        } else {
          const webOut: StoryBatchOutcome = await BiliFeedApi.fetchStoryWebRcmdBatch(cfg, excludeKeys, combinedSeen);
          webSawDegraded = webOut.degraded === true;
          BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, webOut.stale, excludeKeys);
          if (webOut.fresh.length > 0) {
            personalizedBase = webOut.fresh;
            personalizedSourceLabel = '个性化 Web 推荐流';
            personalizedLogTag = 'web_rcmd_auth';
          }
        }
      } else {
        const webOut: StoryBatchOutcome = await BiliFeedApi.fetchStoryWebRcmdBatch(cfg, excludeKeys, combinedSeen);
        webSawDegraded = webOut.degraded === true;
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, webOut.stale, excludeKeys);
        if (webOut.fresh.length > 0) {
          personalizedBase = webOut.fresh;
          personalizedSourceLabel = '个性化 Web 推荐流';
          personalizedLogTag = 'web_rcmd_auth';
        } else {
          const appOut: StoryBatchOutcome = await BiliFeedApi.fetchStoryAppRcmdBatch(displayId, cfg, excludeKeys, combinedSeen);
          BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, appOut.stale, excludeKeys);
          if (appOut.fresh.length > 0) {
            personalizedBase = appOut.fresh;
            personalizedSourceLabel = '个性化 App 推荐流';
            personalizedLogTag = 'app_rcmd_auth';
          }
        }
      }

      if (personalizedBase.length > 0) {
        let combined: VideoCardItem[] = personalizedBase;
        if (blendRelated && (anchorBvid !== '' || anchorAid > 0)) {
          const relParams: Record<string, string> = anchorBvid !== ''
            ? { 'bvid': anchorBvid }
            : { 'aid': String(anchorAid) };
          const relRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/archive/related', relParams);
          if (relRes.ok && relRes.raw !== null) {
            const rawRel = relRes.raw['data'];
            const relItems: VideoCardItem[] = [];
            if (Array.isArray(rawRel)) {
              for (let i = 0; i < rawRel.length && relItems.length < 5; i++) {
                const obj: Record<string, Object> | null = asObj(rawRel[i] as Object);
                if (obj === null) {
                  continue;
                }
                const parsed: VideoCardItem | null = parseStandardVideo(obj, 'story_rel_' + displayId, i);
                if (parsed !== null) {
                  const rk: string = BiliFeedApi.canonicalVideoKey(parsed);
                  if ((excludeKeys === undefined || !excludeKeys.has(rk)) && !combinedSeen.has(rk)) {
                    relItems.push(parsed);
                  }
                }
              }
            }
            const filteredRel: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(relItems, cfg);
            if (filteredRel.length > 0) {
              const merged: VideoCardItem[] = [];
              const seen: Set<string> = new Set<string>();
              const maxLen: number = Math.max(combined.length, filteredRel.length);
              for (let i = 0; i < maxLen; i++) {
                if (i < combined.length) {
                  const wk: string = BiliFeedApi.canonicalVideoKey(combined[i]);
                  if (!seen.has(wk)) {
                    seen.add(wk);
                    merged.push(combined[i]);
                  }
                }
                if (i < filteredRel.length) {
                  const rk: string = BiliFeedApi.canonicalVideoKey(filteredRel[i]);
                  if (!seen.has(rk)) {
                    seen.add(rk);
                    merged.push(filteredRel[i]);
                  }
                }
              }
              combined = merged;
            }
          }
        }
        DiagLog.record('STORY', 'source=' + personalizedLogTag + ' fresh=' + String(combined.length) + ' page=' + String(displayId) + ' aid=' + String(anchorAid));
        return {
          items: combined,
          error: '',
          sourceLabel: personalizedSourceLabel,
          degradedToGuest: false,
          freshCount: combined.length
        };
      }

      if (webSawDegraded) {
        DiagLog.record('STORY', 'auth_all_degraded page=' + String(displayId) + ' stalePool=' + String(allStale.length));
      }
    }

    // 3. 游客模式或个性化源全空时：尝试签名原生访客 Story 流 + 原生竖屏关联流（仅采纳未看过的新条）
    const guestStoryOut: StoryBatchOutcome = await BiliFeedApi.fetchNativeStoryBatch(
      displayId,
      anchorAid,
      anchorCid,
      anchorBvid,
      anchorTrackId,
      '',
      0,
      cfg,
      excludeKeys,
      combinedSeen
    );
    if (guestStoryOut.fresh.length >= 3) {
      DiagLog.record('STORY', 'source=app_story_guest fresh=' + String(guestStoryOut.fresh.length) + ' page=' + String(displayId) + ' aid=' + String(anchorAid));
      return {
        items: guestStoryOut.fresh,
        error: '',
        sourceLabel: loggedIn ? '访客兜底竖屏流' : '访客原生竖屏流',
        degradedToGuest: loggedIn,
        freshCount: guestStoryOut.fresh.length
      };
    }
    BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, guestStoryOut.stale, excludeKeys);

    const guestRelateAid: number = anchorAid > 0
      ? anchorAid
      : ((guestStoryOut.lastAid !== undefined && guestStoryOut.lastAid > 0) ? guestStoryOut.lastAid : BiliFeedApi.storyLastSeedAid);
    if (guestRelateAid > 0) {
      const guestRelExclude: Set<string> = new Set<string>();
      if (excludeKeys !== undefined) {
        excludeKeys.forEach((k: string) => { guestRelExclude.add(k); });
      }
      for (let i = 0; i < guestStoryOut.fresh.length; i++) {
        guestRelExclude.add(BiliFeedApi.canonicalVideoKey(guestStoryOut.fresh[i]));
      }
      const guestRelOut: StoryBatchOutcome = await BiliFeedApi.fetchNativeStoryRelateBatch(
        guestRelateAid,
        displayId,
        '',
        0,
        cfg,
        guestRelExclude,
        combinedSeen
      );
      BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, guestRelOut.stale, excludeKeys);
      if (guestRelOut.fresh.length > 0) {
        const mergedGuest: VideoCardItem[] = guestStoryOut.fresh.concat(guestRelOut.fresh);
        DiagLog.record('STORY', 'source=app_story_guest_relate fresh=' + String(mergedGuest.length) + ' seedAid=' + String(guestRelateAid));
        return {
          items: mergedGuest,
          error: '',
          sourceLabel: loggedIn ? '访客兜底竖屏流' : '访客原生竖屏流',
          degradedToGuest: loggedIn,
          freshCount: mergedGuest.length
        };
      }
    }
    if (guestStoryOut.fresh.length > 0) {
      DiagLog.record('STORY', 'source=app_story_guest fresh=' + String(guestStoryOut.fresh.length) + ' page=' + String(displayId) + ' aid=' + String(anchorAid));
      return {
        items: guestStoryOut.fresh,
        error: '',
        sourceLabel: loggedIn ? '访客兜底竖屏流' : '访客原生竖屏流',
        degradedToGuest: loggedIn,
        freshCount: guestStoryOut.fresh.length
      };
    }

    // 4. 兜底：平滑降级到首页推荐流，严格剔除已看过条目
    const fallback: FeedResult = await BiliFeedApi.fetchRecommend(displayId, 20, false, excludeKeys);
    const freshFallback: VideoCardItem[] = [];
    for (let i = 0; i < fallback.items.length; i++) {
      const it: VideoCardItem = fallback.items[i];
      const k: string = BiliFeedApi.canonicalVideoKey(it);
      if (excludeKeys !== undefined && excludeKeys.has(k)) {
        continue;
      }
      if (combinedSeen.has(k)) {
        BiliFeedApi.appendStaleCandidates(allStale, allStaleKeys, [it], excludeKeys);
      } else {
        freshFallback.push(it);
      }
    }
    if (freshFallback.length > 0) {
      DiagLog.record('STORY', 'source=rcmd_fallback fresh=' + String(freshFallback.length) + ' degraded=' + String(fallback.degradedToGuest === true));
      return {
        items: freshFallback,
        error: fallback.error,
        sourceLabel: (loggedIn && fallback.degradedToGuest !== true) ? '个性化推荐兜底流' : '访客推荐兜底流',
        degradedToGuest: fallback.degradedToGuest === true,
        freshCount: freshFallback.length
      };
    }

    // 5. 全源 0 新条时的最终防白屏保底：仅放行超 6 小时冷却的最旧曝光条（首次冷进空列表时允许最旧条托底）
    const cooledFallback: VideoCardItem[] = BiliFeedApi.pickStoryStaleFallback(allStale, authId, excludeKeys, 6);
    DiagLog.record('STORY', 'source=stale_cooldown items=' + String(cooledFallback.length) + ' pool=' + String(allStale.length));
    return {
      items: cooledFallback,
      error: cooledFallback.length > 0 ? '' : fallback.error,
      sourceLabel: loggedIn ? '冷却回补竖屏流' : '访客冷却竖屏流',
      degradedToGuest: !loggedIn || fallback.degradedToGuest === true,
      freshCount: 0
    };
  }

  private static discoverPool: string[] = [];

  /** 从 B 站 App 搜索广场接口拉取实时「搜索发现」推荐词（支持登录态个性化与游客态兜底） */
  private static async fetchAppSearchDiscoverRaw(
    fromIdx: number,
    isRefresh: boolean,
    allowAccessKey: boolean = true
  ): Promise<string[]> {
    await BiliHttp.ensureBuvid();
    const guestOnly: boolean = PrefsStore.settings().guestRcmdMode;
    const accessKey: string = (allowAccessKey && !guestOnly && BiliHttp.hasLoginCookie())
      ? await BiliAuthApi.ensureAppAccessKey()
      : '';
    const baseParams: Record<string, string> = {
      'from': String(fromIdx >= 0 ? fromIdx : 0),
      'limit': '20'
    };
    if (isRefresh) {
      baseParams['is_refresh'] = '1';
    }
    if (accessKey !== '') {
      baseParams['access_key'] = accessKey;
    }
    const reqParams: Record<string, string> = signLiveAppParams(baseParams);
    const mid: number = (!guestOnly && accessKey !== '') ? BiliHttp.cookieMid() : 0;
    const headers: Record<string, string> = buildAppFeedHeaders(accessKey, mid);
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/search/square',
      reqParams,
      headers
    );
    if (!res.ok || res.raw === null) {
      if ((res.code === -101 || res.code === -663) && accessKey !== '') {
        BiliAuthApi.invalidateAppAccessKey('search_square code=' + String(res.code));
        return await BiliFeedApi.fetchAppSearchDiscoverRaw(fromIdx, isRefresh, false);
      }
      return [];
    }
    const data = res.raw['data'];
    if (!Array.isArray(data)) {
      return [];
    }
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < data.length; i++) {
      const block: Record<string, Object> | null = asObj(data[i] as Object);
      if (block === null || asStr(block['type']) !== 'recommend') {
        continue;
      }
      const sub: Record<string, Object> | null = asObj(block['data']);
      const rawList = sub !== null ? sub['list'] : undefined;
      if (!Array.isArray(rawList)) {
        continue;
      }
      for (let j = 0; j < rawList.length; j++) {
        const item: Record<string, Object> | null = asObj(rawList[j] as Object);
        if (item === null) {
          continue;
        }
        if (asNum(item['is_commercial']) > 0 || asStr(item['business']).toLowerCase() === 'ad') {
          continue;
        }
        let kw: string = asStr(item['show_name']).trim();
        if (kw === '') {
          kw = asStr(item['keyword']).trim();
        }
        if (kw === '') {
          kw = asStr(item['title']).trim();
        }
        if (kw === '') {
          continue;
        }
        const norm: string = kw.toLowerCase();
        if (!seen.has(norm)) {
          seen.add(norm);
          out.push(kw);
        }
      }
    }
    return out;
  }

  /** 拉取搜索「发现」推荐词（优先 App 搜索广场实时词，支持手动换一换避重与离线轮换兜底） */
  static async fetchSearchDiscover(refreshIdx: number = 0, excludeWords: string[] = []): Promise<string[]> {
    const targetCount: number = 8;
    const isRefresh: boolean = refreshIdx > 0;
    const prevSet: Set<string> = new Set<string>();
    for (let i = 0; i < excludeWords.length; i++) {
      const norm: string = excludeWords[i].trim().toLowerCase();
      if (norm !== '') {
        prevSet.add(norm);
      }
    }

    let live: string[] = await BiliFeedApi.fetchAppSearchDiscoverRaw(refreshIdx, isRefresh);
    // 手动换一换时若服务端相邻分桶返回词重叠较多，切换分桶序号补拉一次提升换新率
    if (isRefresh && live.length > 0 && prevSet.size > 0) {
      let freshCount: number = 0;
      for (let i = 0; i < live.length; i++) {
        if (!prevSet.has(live[i].toLowerCase())) {
          freshCount++;
        }
      }
      if (freshCount < 4) {
        const retryLive: string[] = await BiliFeedApi.fetchAppSearchDiscoverRaw(refreshIdx + 7, true);
        if (retryLive.length > 0) {
          const mergedSeen: Set<string> = new Set<string>();
          const merged: string[] = [];
          for (let i = 0; i < retryLive.length; i++) {
            const norm: string = retryLive[i].toLowerCase();
            if (!mergedSeen.has(norm)) {
              mergedSeen.add(norm);
              merged.push(retryLive[i]);
            }
          }
          for (let i = 0; i < live.length; i++) {
            const norm: string = live[i].toLowerCase();
            if (!mergedSeen.has(norm)) {
              mergedSeen.add(norm);
              merged.push(live[i]);
            }
          }
          live = merged;
        }
      }
    }

    // 合并最新在线词到会话候选池（最新优先，最多保留 48 条），供弱网或重复桶时平滑轮换
    if (live.length > 0) {
      const poolSeen: Set<string> = new Set<string>();
      const nextPool: string[] = [];
      for (let i = 0; i < live.length; i++) {
        const norm: string = live[i].toLowerCase();
        if (!poolSeen.has(norm)) {
          poolSeen.add(norm);
          nextPool.push(live[i]);
        }
      }
      for (let i = 0; i < BiliFeedApi.discoverPool.length && nextPool.length < 48; i++) {
        const norm: string = BiliFeedApi.discoverPool[i].toLowerCase();
        if (!poolSeen.has(norm)) {
          poolSeen.add(norm);
          nextPool.push(BiliFeedApi.discoverPool[i]);
        }
      }
      BiliFeedApi.discoverPool = nextPool;
    }

    const out: string[] = [];
    const outSeen: Set<string> = new Set<string>();
    const tryPush = (word: string, skipPrev: boolean): void => {
      if (out.length >= targetCount) {
        return;
      }
      const clean: string = word.trim();
      if (clean === '') {
        return;
      }
      const norm: string = clean.toLowerCase();
      if (outSeen.has(norm)) {
        return;
      }
      if (skipPrev && prevSet.has(norm)) {
        return;
      }
      outSeen.add(norm);
      out.push(clean);
    };

    // 1. 优先填入本轮在线新词（避开当前已展示词）
    for (let i = 0; i < live.length && out.length < targetCount; i++) {
      tryPush(live[i], true);
    }
    // 2. 不足时从会话在线词池按刷新次数偏移轮换补齐（仍尽量避开上一屏）
    if (out.length < targetCount && BiliFeedApi.discoverPool.length > 0) {
      const poolLen: number = BiliFeedApi.discoverPool.length;
      const start: number = (refreshIdx * targetCount) % poolLen;
      for (let i = 0; i < poolLen && out.length < targetCount; i++) {
        tryPush(BiliFeedApi.discoverPool[(start + i) % poolLen], true);
      }
    }
    // 3. 若在线词总数较少导致避重后不足，再回填在线词，优先保证实时内容
    for (let i = 0; i < live.length && out.length < targetCount; i++) {
      tryPush(live[i], false);
    }
    if (out.length >= targetCount) {
      return out;
    }

    // 4. 兜底链路：App 广场接口不可用时回退 Web 搜索默认词 + 分批轮换精选词池
    const defRes: HttpJsonResult = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/default', {});
    if (defRes.ok && defRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(defRes.raw['data']);
      const show: string = d !== null ? asStr(d['show_name']) : '';
      tryPush(show, isRefresh);
    }
    const presets: string[] = [
      '鸿蒙 HarmonyOS', '科技数码评测', '影视飓风', '罗翔说刑法', '原神', '4K HDR 演示', '独立游戏', '纪录片',
      '番剧推荐', 'AI 大模型', '黑神话悟空', '装机教程', '美食探店', '极客湾', '哔哩哔哩精选', '手工制作',
      '游戏实况', '数码开箱', '科普冷知识', '音乐现场', '摄影后期', '动漫混剪', '历史人文', '健身教学'
    ];
    const presetStart: number = (refreshIdx * targetCount) % presets.length;
    for (let i = 0; i < presets.length && out.length < targetCount; i++) {
      tryPush(presets[(presetStart + i) % presets.length], true);
    }
    for (let i = 0; i < presets.length && out.length < targetCount; i++) {
      tryPush(presets[(presetStart + i) % presets.length], false);
    }
    return out;
  }

  static async fetchHot(page: number, ps: number = 20): Promise<FeedResult> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/popular',
      { 'pn': String(page), 'ps': String(ps) }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载热门失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const noMoreFlag: boolean = data !== null && (data['no_more'] === true || asNum(data['no_more']) === 1);
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '', rawCount: 0, noMore: true };
    }
    const out: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'hot', i, true);
      if (item !== null && !seen.has(item.id)) {
        seen.add(item.id);
        out.push(item);
      }
    }
    return {
      items: HomeFilterEngine.filterVideosForScope(out, 'hot'),
      error: '',
      rawCount: out.length,
      noMore: noMoreFlag || out.length === 0
    };
  }

  /** 每周必看（归位到「热门」子频道） */
  static async fetchWeeklyLatest(): Promise<FeedResult> {
    const listRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/popular/series/list');
    let latestNum: number = 0;
    if (listRes.ok && listRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(listRes.raw['data']);
      const list = data !== null ? data['list'] : undefined;
      if (Array.isArray(list) && list.length > 0) {
        const first: Record<string, Object> | null = asObj(list[0] as Object);
        if (first !== null) {
          latestNum = asNum(first['number']);
        }
      }
    }
    if (latestNum <= 0) {
      return { items: [], error: '暂无每周必看期数' };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/popular/series/one',
      { 'number': String(latestNum) }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载每周必看失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '' };
    }
    const out: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'weekly', i, true);
      if (item !== null && !seen.has(item.id)) {
        seen.add(item.id);
        if (item.badgeText === '') {
          item.badgeText = '第' + latestNum + '期';
        }
        out.push(item);
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'hot'), error: '' };
  }

  /** 入站必刷（归位到「热门」子频道） */
  static async fetchPrecious(): Promise<FeedResult> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/popular/precious',
      { 'page_size': '40', 'page': '1' }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载入站必刷失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '' };
    }
    const out: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'precious', i, true);
      if (item !== null && !seen.has(item.id)) {
        seen.add(item.id);
        if (item.badgeText === '') {
          item.badgeText = '入站必刷';
        }
        out.push(item);
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'hot'), error: '' };
  }

  static async fetchRanking(rid: number = 0): Promise<FeedResult> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/ranking/v2',
      { 'rid': String(rid), 'type': 'all' }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载排行榜失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '' };
    }
    const out: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'rank_' + rid, i, true);
      if (item !== null && !seen.has(item.id)) {
        seen.add(item.id);
        item.badgeText = 'TOP ' + (i + 1);
        out.push(item);
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'rank'), error: '' };
  }

  /**
   * 拉取 B 站官方新版主分区视频流（`/x/web-interface/region/feed/rcmd`，`from_region` 为 1001..1031）：
   * - 必须先确保 `buvid3`/`buvid4` 就绪以规避游客 412 风控拦截；
   * - `request_cnt` 严格限制在 1..20（实测超过 20 会触发 code 62013 参数报错）；
   * - 兼容 `cover` / `author.{mid,name}` / `rec_reason` / `trackid` 字段，过滤非视频卡片，并接入统一内容过滤引擎；
   * - 分区频道是用户显式选择的频道，必须按 'zone' 作用域仅应用全局黑名单，严禁套用首页 'rcmd' 专属筛选
   *   （屏蔽分区/仅看分区/仅看UP/关键词/质量阈值），否则一次「减少该分区推荐」会让整个分区频道永久空列表。
   */
  static async fetchRegionFeed(
    regionTid: number,
    page: number = 1,
    pageSize: number = 20,
    regionLabel: string = ''
  ): Promise<FeedResult> {
    const safeTid: number = Number.isFinite(regionTid) && regionTid > 0 ? Math.floor(regionTid) : 0;
    if (safeTid <= 0) {
      return { items: [], error: '无效的分区编号', rawCount: 0, noMore: true };
    }
    const safePage: number = Number.isFinite(page) && page >= 1 ? Math.floor(page) : 1;
    const safeCnt: number = Math.max(1, Math.min(20, Number.isFinite(pageSize) ? Math.floor(pageSize) : 20));
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/region/feed/rcmd',
      {
        'display_id': String(safePage),
        'request_cnt': String(safeCnt),
        'from_region': String(safeTid),
        'device': 'web',
        'plat': '30'
      },
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (!res.ok || res.raw === null) {
      if (res.code === 62011) {
        return { items: [], error: '', rawCount: 0, noMore: true };
      }
      return {
        items: [],
        error: res.message !== '' ? res.message : '加载分区视频失败',
        rawCount: 0,
        noMore: false
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['archives'] : undefined;
    if (!Array.isArray(rawList) || rawList.length === 0) {
      return { items: [], error: '', rawCount: 0, noMore: true };
    }
    const out: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < rawList.length; i++) {
      const raw: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (raw === null) {
        continue;
      }
      const gotoVal: string = asStr(raw['goto']).trim();
      if (gotoVal !== '' && gotoVal !== 'av' && gotoVal !== 'vertical_av') {
        continue;
      }
      const rawBvid: string = asStr(raw['bvid']);
      const aid: number = asNum(raw['aid'] ?? raw['id']);
      const bvid: string = rawBvid !== '' ? rawBvid : (aid > 0 ? avToBv(aid) : '');
      if (bvid === '' && aid <= 0) {
        continue;
      }
      const videoKey: string = bvid !== '' ? bvid : String(aid);
      const cardId: string = 'zone_' + String(safeTid) + '_' + videoKey;
      if (seen.has(cardId)) {
        continue;
      }
      seen.add(cardId);
      const authorObj: Record<string, Object> | null = asObj(raw['author']) ?? asObj(raw['owner']);
      const stat: Record<string, Object> | null = asObj(raw['stat']);
      const rawCover: string = asStr(raw['cover']) !== '' ? asStr(raw['cover']) : asStr(raw['pic']);
      const recReason: string = asStr(raw['rec_reason']).trim();
      const rawCharge: boolean = ChargeContentLabel.detectFromRaw(raw) ||
        ChargeContentLabel.isChargeBadgeText(recReason);
      if (bvid !== '' && rawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const isCharge: boolean = rawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      const pubdate: number = asNum(raw['pubdate']);
      if (aid > 0 && pubdate > 0) {
        VideoPubdateCache.rememberSilent(aid, pubdate);
      }
      const rawReply: Object | undefined = pickRawOptionalStat(stat, raw, null, 'reply');
      const rawFav: Object | undefined = pickRawOptionalStat(stat, raw, null, 'favorite', 'favorites');
      const trackVal: string = asStr(raw['trackid'] ?? raw['track_id']).trim();
      const tnameVal: string = asStr(raw['tname']) !== ''
        ? asStr(raw['tname'])
        : (asStr(raw['tname_v2']) !== '' ? asStr(raw['tname_v2']) : regionLabel);
      let dimW: number | undefined = undefined;
      let dimH: number | undefined = undefined;
      if (gotoVal === 'vertical_av') {
        dimW = 720;
        dimH = 1280;
      }
      out.push({
        id: cardId,
        bvid: bvid,
        aid: aid,
        cid: asNum(raw['cid']),
        title: Format.stripHtml(asStr(raw['title'])),
        cover: Format.imgUrl(rawCover, 480),
        ownerName: authorObj !== null ? asStr(authorObj['name']) : asStr(raw['author']),
        ownerMid: authorObj !== null ? asNum(authorObj['mid']) : asNum(raw['mid']),
        ownerFace: authorObj !== null && asStr(authorObj['face']) !== ''
          ? Format.imgUrl(asStr(authorObj['face']), 100)
          : '',
        viewCount: extractStandardFeedViewCount(stat, raw),
        danmakuCount: stat !== null ? parseCountText(stat['danmaku'] ?? stat['danmakus']) : 0,
        likeCount: stat !== null ? asNum(stat['like']) : asNum(raw['like']),
        replyCount: parseOptionalCount(rawReply),
        favoriteCount: parseOptionalCount(rawFav),
        duration: typeof raw['duration'] === 'string'
          ? parseDurationText(raw['duration'] as string)
          : asNum(raw['duration']),
        pubdate: pubdate,
        tname: tnameVal,
        badgeText: recReason,
        isLive: false,
        roomId: 0,
        progressSec: 0,
        width: dimW,
        height: dimH,
        isChargeOnly: isCharge,
        tid: safeTid,
        trackId: trackVal !== '' ? trackVal : undefined
      });
    }
    const filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(out, 'zone');
    return {
      items: filtered,
      error: '',
      rawCount: out.length,
      noMore: filtered.length === 0
    };
  }

  static async fetchLiveList(page: number = 1, pageSize: number = 24): Promise<FeedResult> {
    return await BiliFeedApi.fetchLiveByArea(0, page, pageSize);
  }

  /**
   * 拉取 B 站结构化实时热搜榜（默认 50 条完整榜单，三路容灾降级）：
   * 1) 首选 Web WBI /x/web-interface/wbi/search/square?limit=N（最高 50 条，含官方角标 icon 与热度 heat_score）；
   * 2) 失败或仅返回降级短列表时补充请求官方 App 完整榜单 /x/v2/search/trending/ranking?limit=N；
   * 3) 最后兜底 s.search.bilibili.com/main/hotword?limit=N；统一经 parseSearchHotItemList 去广告、去重与顺位重排。
   */
  static async fetchHotSearchList(limit: number = SEARCH_HOT_FULL_LIMIT): Promise<SearchHotItem[]> {
    const cap: number = clampSearchHotLimit(limit);
    const minAcceptableFull: number = cap > SEARCH_HOT_PREVIEW_LIMIT ? Math.min(cap, 20) : 1;
    let best: SearchHotItem[] = [];

    const wbiRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/square',
      { 'limit': String(cap) }
    );
    if (wbiRes.ok && wbiRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(wbiRes.raw['data']);
      const trending: Record<string, Object> | null = data !== null ? asObj(data['trending']) : null;
      const list = trending !== null ? trending['list'] : undefined;
      const parsed: SearchHotItem[] = parseSearchHotItemList(list as Object | undefined, cap);
      if (parsed.length > best.length) {
        best = parsed;
      }
    }
    if (best.length >= minAcceptableFull) {
      return best;
    }

    const appRes: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/search/trending/ranking',
      { 'limit': String(cap) },
      { '__no_cookie__': '1', 'user-agent': LIVE_APP_UA }
    );
    if (appRes.ok && appRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(appRes.raw['data']);
      const list = data !== null ? data['list'] : undefined;
      const parsed: SearchHotItem[] = parseSearchHotItemList(list as Object | undefined, cap);
      if (parsed.length > best.length) {
        best = parsed;
      }
    }
    if (best.length >= minAcceptableFull) {
      return best;
    }

    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://s.search.bilibili.com/main/hotword',
      { 'limit': String(cap) }
    );
    if (res.raw !== null) {
      const list = res.raw['list'];
      const parsed: SearchHotItem[] = parseSearchHotItemList(list as Object | undefined, cap);
      if (parsed.length > best.length) {
        best = parsed;
      }
    }
    return best;
  }

  static async fetchHotSearch(): Promise<string[]> {
    const items: SearchHotItem[] = await BiliFeedApi.fetchHotSearchList(SEARCH_HOT_FULL_LIMIT);
    const out: string[] = [];
    for (let i = 0; i < items.length; i++) {
      out.push(items[i].showName);
    }
    return out;
  }

  /**
   * 官方直播分区目录（用于自定义添加特定游戏等子分区）：
   * - 接口 /room/v1/Area/getList?need_web_subset=1 为公开 Web 配置接口，返回全部父分区及其子分区列表；
   * - 结果缓存在内存中，打开分区管理面板时免重复请求，空结果/失败不写入缓存便于重试。
   */
  static async fetchLiveAreaGroups(forceRefresh: boolean = false): Promise<LiveAreaGroupsResult> {
    if (!forceRefresh && BiliFeedApi.liveAreaGroupsCache.length > 0) {
      return { groups: BiliFeedApi.liveAreaGroupsCache, error: '' };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/room/v1/Area/getList',
      { 'need_web_subset': '1' },
      { 'referer': 'https://live.bilibili.com/' }
    );
    if (!res.ok || res.raw === null) {
      return { groups: [], error: res.message !== '' ? res.message : '加载直播分区目录失败' };
    }
    const groups: LiveAreaGroup[] = parseLiveAreaGroups(res.raw['data']);
    if (groups.length === 0) {
      return { groups: [], error: '未获取到直播分区目录' };
    }
    BiliFeedApi.liveAreaGroupsCache = groups;
    return { groups: groups, error: '' };
  }

  /** 直播分区筛选列表（使用无 -352 风控的签名 App 接口 /room/v3/Area/getRoomList；areaId > 0 时精确筛选特定子分区） */
  static async fetchLiveByArea(
    parentAreaId: number,
    page: number = 1,
    pageSize: number = 24,
    areaId: number = 0
  ): Promise<FeedResult> {
    const parentId: number = parentAreaId > 0 ? Math.floor(parentAreaId) : 0;
    const childId: number = Number.isFinite(areaId) && areaId > 0 ? Math.floor(areaId) : 0;
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/room/v3/Area/getRoomList',
      signLiveAppParams({
        'parent_area_id': String(parentId),
        'area_id': String(childId),
        'cate_id': '0',
        'page': String(page),
        'page_size': String(pageSize),
        'sort_type': 'online'
      }),
      { 'user-agent': LIVE_APP_UA }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载直播列表失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const totalCount: number = data !== null ? asNum(data['count']) : 0;
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '', rawCount: 0, noMore: true };
    }
    const out: VideoCardItem[] = [];
    const seenRooms: Set<number> = new Set<number>();
    for (let i = 0; i < rawList.length && out.length < pageSize; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const roomId: number = asNum(obj['roomid']);
      if (roomId <= 0 || seenRooms.has(roomId)) {
        continue;
      }
      seenRooms.add(roomId);
      const watched: Record<string, Object> | null = asObj(obj['watched_show']);
      const rawCover: string = asStr(obj['cover'] ?? obj['user_cover'] ?? obj['system_cover']);
      out.push({
        id: 'live_a_' + parentId + (childId > 0 ? ('_' + childId) : '') + '_' + roomId,
        bvid: '',
        aid: roomId,
        cid: roomId,
        title: Format.stripHtml(asStr(obj['title'])),
        cover: Format.imgUrl(rawCover, 480),
        ownerName: asStr(obj['uname']),
        ownerMid: asNum(obj['uid']),
        ownerFace: Format.imgUrl(asStr(obj['face']), 100),
        viewCount: watched !== null ? asNum(watched['num']) : asNum(obj['online']),
        danmakuCount: 0,
        likeCount: 0,
        duration: 0,
        pubdate: 0,
        tname: asStr(obj['area_name']),
        badgeText: '直播中',
        isLive: true,
        roomId: roomId,
        progressSec: 0
      });
    }
    const noMoreLive: boolean = out.length === 0 || (totalCount > 0 && page * pageSize >= totalCount);
    return {
      items: HomeFilterEngine.filterVideosForScope(out, 'rcmd'),
      error: '',
      rawCount: out.length,
      noMore: noMoreLive
    };
  }

  /** 拉取我关注的正在开播 UP 主直播间列表（优先 /xlive/web-ucenter/user/following，首屏空时以动态 portal + 批量状态兜底） */
  static async fetchFollowingLive(page: number = 1, pageSize: number = 29): Promise<FeedResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { items: [], error: 'NEED_LOGIN' };
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-ucenter/user/following',
      {
        'page': String(page),
        'page_size': String(pageSize),
        'ignoreRecord': '1',
        'hit_ab': 'true'
      },
      { 'referer': 'https://live.bilibili.com/' }
    );
    const out: VideoCardItem[] = [];
    const seenRooms: Set<number> = new Set<number>();
    if (res.ok && res.raw !== null) {
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const rawList = data !== null ? data['list'] : undefined;
      if (Array.isArray(rawList)) {
        for (let i = 0; i < rawList.length; i++) {
          const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
          if (obj === null) {
            continue;
          }
          const liveStatus: number = asNum(obj['live_status']);
          if (liveStatus !== 1) {
            continue;
          }
          const roomId: number = asNum(obj['roomid'] ?? obj['room_id']);
          if (roomId <= 0 || seenRooms.has(roomId)) {
            continue;
          }
          seenRooms.add(roomId);
          const watched: Record<string, Object> | null = asObj(obj['watched_show']);
          const rawCover: string = asStr(obj['room_cover'] ?? obj['cover'] ?? obj['keyframe'] ?? obj['face']);
          const areaName: string = asStr(obj['area_name_v2'] ?? obj['area_name'] ?? obj['parent_area_name']);
          out.push({
            id: 'live_f_' + roomId + '_' + page,
            bvid: '',
            aid: roomId,
            cid: roomId,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(rawCover, 480),
            ownerName: asStr(obj['uname']),
            ownerMid: asNum(obj['uid']),
            ownerFace: Format.imgUrl(asStr(obj['face']), 100),
            viewCount: watched !== null ? asNum(watched['num']) : asNum(obj['online']),
            danmakuCount: 0,
            likeCount: 0,
            duration: 0,
            pubdate: 0,
            tname: areaName,
            badgeText: '关注直播',
            isLive: true,
            roomId: roomId,
            progressSec: 0
          });
        }
      }
    }
    if (out.length > 0 || page > 1) {
      if (!res.ok && out.length === 0) {
        return {
          items: [],
          error: res.message !== '' ? res.message : '加载关注直播失败',
          rawCount: 0,
          noMore: false
        };
      }
      return {
        items: HomeFilterEngine.filterVideosForScope(out, 'rcmd'),
        error: '',
        rawCount: out.length,
        noMore: out.length < Math.min(20, pageSize)
      };
    }

    // 兜底：从动态 portal 的 live_users 拉取关注开播 UP，并用 get_status_info_by_uids 补全封面与分区
    const portalRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
      { 'up_list_more': '1', 'web_location': '333.1365' },
      { 'referer': 'https://t.bilibili.com/', 'origin': 'https://t.bilibili.com' }
    );
    if (!portalRes.ok || portalRes.raw === null) {
      if (!res.ok) {
        return { items: [], error: res.message !== '' ? res.message : '加载关注直播失败' };
      }
      return { items: [], error: '' };
    }
    const pData: Record<string, Object> | null = asObj(portalRes.raw['data']);
    const liveUsers: Record<string, Object> | null = pData !== null ? asObj(pData['live_users']) : null;
    const items = liveUsers !== null ? liveUsers['items'] : undefined;
    if (!Array.isArray(items) || items.length === 0) {
      return { items: [], error: '' };
    }
    const uids: number[] = [];
    for (let i = 0; i < items.length; i++) {
      const o: Record<string, Object> | null = asObj(items[i] as Object);
      const mid: number = o !== null ? asNum(o['mid']) : 0;
      if (mid > 0) {
        uids.push(mid);
      }
    }
    let statusMap: Record<string, Object> | null = null;
    if (uids.length > 0) {
      const qsParts: string[] = [];
      for (let i = 0; i < uids.length && i < 40; i++) {
        qsParts.push('uids[]=' + String(uids[i]));
      }
      const stRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/room/v1/Room/get_status_info_by_uids?' + qsParts.join('&'),
        undefined,
        { 'referer': 'https://live.bilibili.com/' }
      );
      if (stRes.ok && stRes.raw !== null) {
        statusMap = asObj(stRes.raw['data']);
      }
    }
    for (let i = 0; i < items.length; i++) {
      const o: Record<string, Object> | null = asObj(items[i] as Object);
      if (o === null) {
        continue;
      }
      const mid: number = asNum(o['mid']);
      const st: Record<string, Object> | null = statusMap !== null ? asObj(statusMap[String(mid)]) : null;
      let roomId: number = asNum(o['room_id']);
      if (roomId <= 0 && st !== null) {
        roomId = asNum(st['room_id']);
      }
      if (roomId <= 0) {
        const jumpUrl: string = asStr(o['jump_url']);
        const m: RegExpMatchArray | null = jumpUrl.match(/live\.bilibili\.com\/(\d+)/);
        if (m !== null && m.length > 1) {
          roomId = asNum(m[1]);
        }
      }
      if (roomId <= 0 || seenRooms.has(roomId)) {
        continue;
      }
      seenRooms.add(roomId);
      const rawCover: string = st !== null
        ? asStr(st['cover_from_user'] ?? st['keyframe'] ?? o['face'])
        : asStr(o['face']);
      const title: string = asStr(o['title']) !== ''
        ? asStr(o['title'])
        : (st !== null ? asStr(st['title']) : (asStr(o['uname']) + ' 的直播间'));
      out.push({
        id: 'live_f_' + roomId + '_1',
        bvid: '',
        aid: roomId,
        cid: roomId,
        title: Format.stripHtml(title),
        cover: Format.imgUrl(rawCover, 480),
        ownerName: asStr(o['uname']),
        ownerMid: mid,
        ownerFace: Format.imgUrl(asStr(o['face']), 100),
        viewCount: st !== null ? asNum(st['online']) : 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: 0,
        pubdate: 0,
        tname: st !== null ? asStr(st['area_v2_name'] ?? st['area_name']) : '',
        badgeText: '关注直播',
        isLive: true,
        roomId: roomId,
        progressSec: 0
      });
    }
    return {
      items: HomeFilterEngine.filterVideosForScope(out, 'rcmd'),
      error: '',
      rawCount: out.length,
      noMore: true
    };
  }

  /** 拉取番剧 / 国创 / 纪录片 / 电影 / 电视剧 PGC 索引列表（携带 hasNext/error，供分页状态机消费） */
  static async fetchBangumiIndexPage(
    seasonType: number = 1,
    page: number = 1,
    pageSize: number = 21
  ): Promise<BangumiFeedResult> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/pgc/season/index/result',
      {
        'st': String(seasonType),
        'season_type': String(seasonType),
        'order': '2',
        'sort': '0',
        'page': String(page),
        'pagesize': String(pageSize),
        'type': '1'
      }
    );
    if (!res.ok || res.raw === null) {
      return {
        items: [],
        hasNext: true,
        rawCount: 0,
        error: res.message !== '' ? res.message : '加载番剧失败'
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const hasNextVal: number = data !== null ? asNum(data['has_next'], 0) : 0;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], hasNext: false, rawCount: 0, error: '' };
    }
    const out: BangumiCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const sid: number = asNum(o['season_id']);
      if (sid <= 0) {
        continue;
      }
      const orderInfo: string = asStr(o['order']);
      out.push({
        seasonId: sid,
        epId: asNum(o['first_ep']),
        title: asStr(o['title']),
        cover: Format.imgUrl(asStr(o['cover']), 480),
        badge: asStr(o['badge']),
        indexShow: asStr(o['index_show']),
        score: asStr(o['score']),
        desc: orderInfo !== '' ? orderInfo : asStr(o['subTitle']),
        seasonTypeName: seasonType === 1 ? '番剧' : (seasonType === 4 ? '国创' : (seasonType === 3 ? '纪录片' : (seasonType === 2 ? '电影' : (seasonType === 7 ? '综艺' : '电视剧'))))
      });
    }
    return {
      items: out,
      hasNext: hasNextVal === 1 && out.length > 0,
      rawCount: out.length,
      error: ''
    };
  }

  /** 拉取番剧 / 国创 / 纪录片 / 电影 / 电视剧 PGC 索引列表（对齐 PiliPlus 番剧频道） */
  static async fetchBangumiIndex(seasonType: number = 1, page: number = 1, pageSize: number = 21): Promise<BangumiCardItem[]> {
    const res: BangumiFeedResult = await BiliFeedApi.fetchBangumiIndexPage(seasonType, page, pageSize);
    return res.items;
  }

  /** 实时搜索联想词建议（对齐 PiliPlus） */
  static async fetchSearchSuggest(term: string): Promise<string[]> {
    const clean: string = term.trim();
    if (clean === '') {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://s.search.bilibili.com/main/suggest',
      { 'term': clean, 'main_ver': 'v1' }
    );
    if (res.raw === null) {
      return [];
    }
    const result: Record<string, Object> | null = asObj(res.raw['result']);
    const tags = result !== null ? result['tag'] : undefined;
    if (!Array.isArray(tags)) {
      return [];
    }
    const out: string[] = [];
    for (let i = 0; i < tags.length && out.length < 8; i++) {
      const t: Record<string, Object> | null = asObj(tags[i] as Object);
      if (t !== null) {
        const v: string = Format.stripHtml(asStr(t['value'] ?? t['name']));
        if (v !== '' && out.indexOf(v) < 0) {
          out.push(v);
        }
      }
    }
    return out;
  }

  private static buildWebSearchHeaders(keyword: string): Record<string, string> {
    return {
      'origin': 'https://search.bilibili.com',
      'referer': 'https://search.bilibili.com/all?keyword=' + encodeURIComponent(keyword)
    };
  }

  private static convertGrpcSearchVideo(
    raw: GrpcSearchVideoRaw,
    idxPrefix: string,
    idx: number
  ): VideoCardItem {
    const bvid: string = raw.bvid !== '' ? raw.bvid : (raw.aid > 0 ? avToBv(raw.aid) : '');
    const videoKey: string = bvid !== '' ? bvid : String(raw.aid);
    const rawCharge: boolean = raw.isChargeOnly || ChargeContentLabel.isChargeBadgeText(raw.badgeText);
    if (bvid !== '' && rawCharge) {
      ChargeContentLabel.rememberVideoCharge(bvid, true);
    }
    const isCharge: boolean = rawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
    const cachedNotice: ContentNoticeInfo | null = bvid !== '' ? AiContentLabel.getCachedVideoNotice(bvid) : null;
    const effMsg: string = cachedNotice !== null ? cachedNotice.msg : '';
    const effLink: string = cachedNotice !== null ? cachedNotice.link : '';
    const viewCount: number = raw.play > 0 ? raw.play : parseCountText(raw.viewContent);
    if (raw.aid > 0 && raw.ptime > 0) {
      VideoPubdateCache.rememberSilent(raw.aid, raw.ptime);
    }
    return {
      id: idxPrefix + '_' + videoKey + '_' + idx,
      bvid: bvid,
      aid: raw.aid,
      cid: raw.cid,
      title: Format.stripHtml(raw.title),
      cover: Format.imgUrl(raw.cover, 480),
      ownerName: Format.stripHtml(raw.author),
      ownerMid: raw.mid,
      ownerFace: Format.imgUrl(raw.face, 100),
      viewCount: viewCount,
      danmakuCount: raw.danmaku,
      likeCount: 0,
      duration: parseSearchDurationText(raw.durationText),
      pubdate: raw.ptime,
      tname: '',
      badgeText: raw.badgeText,
      isLive: false,
      roomId: 0,
      progressSec: 0,
      width: raw.width,
      height: raw.height,
      isChargeOnly: isCharge,
      trackId: raw.trackId !== '' ? raw.trackId : undefined,
      argueMsg: effMsg !== '' ? effMsg : undefined,
      argueLink: effLink !== '' ? effLink : undefined,
      isAigc: AiContentLabel.isAiNotice(effMsg) ? true : undefined
    };
  }

  private static convertGrpcSearchAuthor(raw: GrpcSearchAuthorRaw): SearchUpItem {
    const verifyDesc: string = Format.stripHtml(raw.officialVerifyDesc).trim();
    return {
      mid: raw.mid,
      uname: Format.stripHtml(raw.uname),
      face: Format.imgUrl(raw.face, 120),
      sign: raw.sign,
      fans: raw.fans,
      videos: raw.archives,
      officialVerify: raw.officialVerifyType >= 0 ? raw.officialVerifyType : undefined,
      officialDesc: verifyDesc !== '' ? verifyDesc : undefined,
      officialVerifyType: raw.officialVerifyType,
      officialVerifyDesc: verifyDesc,
      isLive: raw.isLive && raw.roomId > 0,
      roomId: raw.roomId,
      level: raw.level,
      isUpuser: raw.isUp
    };
  }

  private static convertGrpcSearchBangumi(raw: GrpcSearchBangumiRaw): BangumiCardItem {
    const typeName: string = raw.seasonTypeName !== '' ? raw.seasonTypeName : '番剧';
    return {
      seasonId: raw.seasonId,
      epId: raw.epId,
      title: Format.stripHtml(raw.title),
      cover: Format.imgUrl(raw.cover, 480),
      badge: typeName,
      indexShow: raw.indexShow,
      score: raw.score,
      desc: Format.stripHtml(raw.desc),
      seasonTypeName: typeName
    };
  }

  /** 调用 B 站官方移动端 gRPC 搜索接口 `bilibili.polymer.app.search.v1.Search/SearchAll` */
  private static async fetchSearchAllGrpc(
    keyword: string,
    grpcOrder: number,
    duration: number,
    nextCursor: string,
    forceOriginal: boolean,
    tidList: string = ''
  ): Promise<SearchAllGrpcDecoded | null> {
    const reqBytes: Uint8Array = encodeSearchAllReq({
      keyword: keyword,
      order: grpcOrder,
      tidList: tidList,
      durationList: mapDurationToGrpcDurationList(duration),
      isOrgQuery: forceOriginal,
      pageSize: 20,
      nextCursor: nextCursor
    });
    const framed: ArrayBuffer = frameGrpcPayload(reqBytes);
    const appBuvid: string = BiliHttp.appBuvid();
    const wantsAuth: boolean = BiliHttp.hasLoginCookie();
    const accessKey: string = wantsAuth ? await BiliAuthApi.ensureAppAccessKey() : '';
    const mid: number = (wantsAuth && accessKey !== '') ? BiliHttp.cookieMid() : 0;
    const eid: string = mid > 0 ? BiliHttp.auroraEid(mid) : '';

    const executeOnce = async (ak: string, reqMid: number, reqEid: string): Promise<SearchAllGrpcDecoded | null> => {
      const headers: Record<string, string> = buildAppGrpcHeaders(appBuvid, ak, reqMid, reqEid);
      const res: HttpBytesResult = await BiliHttp.postRawBytes(BILI_GRPC_BASE + BILI_GRPC_SEARCH_ALL, framed, headers);
      const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
      if (st.grpcStatus > 0) {
        DiagLog.record('SEARCH', 'grpc_err st=' + String(st.grpcStatus) + ' code=' + String(st.bizCode));
        if ((st.bizCode === -101 || st.bizCode === -663) && ak !== '') {
          BiliAuthApi.invalidateAppAccessKey('search_grpc code=' + String(st.bizCode));
        }
        return null;
      }
      if (!res.ok || res.data === null || res.data.byteLength < 5) {
        DiagLog.record('SEARCH', 'grpc_empty http=' + String(res.statusCode));
        return null;
      }
      const unframed: GrpcUnframeResult = unframeGrpcPayload(res.data);
      if (!unframed.ok || unframed.payload === null) {
        DiagLog.record('SEARCH', 'grpc_unframe_fail ' + unframed.errorMsg);
        return null;
      }
      return decodeSearchAllReply(unframed.payload, keyword);
    };

    const first: SearchAllGrpcDecoded | null = await executeOnce(accessKey, mid, eid);
    if (first !== null) {
      return first;
    }
    if (accessKey !== '') {
      // 登录凭据异常时自动降级游客 gRPC 重试，避免过期 access_key 阻断搜索
      return await executeOnce('', 0, '');
    }
    return null;
  }

  /** 专供 `order=stow`（最多收藏，gRPC 综合枚举未开放）的官方 App REST `/x/v2/search` 通道 */
  private static async fetchSearchAppRest(
    keyword: string,
    page: number,
    order: string,
    duration: number,
    forceOriginal: boolean
  ): Promise<AppRestSearchOutcome | null> {
    const wantsAuth: boolean = BiliHttp.hasLoginCookie();
    const accessKey: string = wantsAuth ? await BiliAuthApi.ensureAppAccessKey() : '';
    const mid: number = (wantsAuth && accessKey !== '') ? BiliHttp.cookieMid() : 0;
    const baseParams: Record<string, string> = {
      'keyword': keyword,
      'pn': String(Math.max(1, page)),
      'ps': '20',
      'order': order,
      'highlight': '1',
      'c_locale': 'zh_CN',
      's_locale': 'zh_CN'
    };
    const durStr: string = mapDurationToGrpcDurationList(duration);
    if (durStr !== '') {
      baseParams['duration_list'] = durStr;
    }
    if (forceOriginal) {
      baseParams['is_org_query'] = '1';
    }
    if (accessKey !== '') {
      baseParams['access_key'] = accessKey;
    }
    const signed: Record<string, string> = signLiveAppParams(baseParams);
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/search',
      signed,
      buildAppFeedHeaders(accessKey, mid)
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawItems = data !== null ? data['item'] : undefined;
    if (!Array.isArray(rawItems)) {
      return null;
    }
    const videos: VideoCardItem[] = [];
    const seenVideoKeys: Set<string> = new Set<string>();
    const authors: SearchUpItem[] = [];
    let correctedKeyword: string = '';
    for (let i = 0; i < rawItems.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawItems[i] as Object);
      if (obj === null) {
        continue;
      }
      const gotoVal: string = asStr(obj['goto']);
      if (gotoVal === 'suggest_keyword') {
        const extracted: string = extractCorrectedKeywordFromSuggest(
          asStr(obj['content']), asStr(obj['title']), keyword
        );
        if (extracted !== '') {
          correctedKeyword = extracted;
        }
        continue;
      }
      if (gotoVal === 'author_new' || gotoVal === 'author') {
        const aMid: number = Math.floor(asNum(obj['mid'] ?? obj['param']));
        if (aMid <= 0) {
          continue;
        }
        const ov: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(obj);
        const verifyDesc: string = Format.stripHtml(ov.title).trim();
        const roomId: number = Math.max(0, Math.floor(asNum(obj['roomid'] ?? obj['room_id'])));
        const liveStatus: number = Math.floor(asNum(obj['live_status']));
        authors.push({
          mid: aMid,
          uname: Format.stripHtml(asStr(obj['title'] ?? obj['uname'])),
          face: Format.imgUrl(asStr(obj['cover'] ?? obj['face']), 120),
          sign: asStr(obj['sign']),
          fans: Math.max(0, Math.floor(asNum(obj['fans']))),
          videos: Math.max(0, Math.floor(asNum(obj['archives'] ?? obj['videos']))),
          officialVerify: ov.type >= 0 ? ov.type : undefined,
          officialDesc: verifyDesc !== '' ? verifyDesc : undefined,
          officialVerifyType: ov.type,
          officialVerifyDesc: verifyDesc,
          isLive: liveStatus === 1 && roomId > 0,
          roomId: roomId,
          level: Math.max(0, Math.floor(asNum(obj['level']))),
          isUpuser: obj['is_up'] === true || asNum(obj['archives'] ?? obj['videos']) > 0
        });
        continue;
      }
      if (!isSupportedAppSearchVideoGoto(gotoVal)) {
        continue;
      }
      const inlineObj: Record<string, Object> | null = asObj(obj['ugc_inline']);
      const inlinePlayerArgs: Record<string, Object> | null =
        inlineObj !== null ? asObj(inlineObj['player_args']) : null;
      const inlineSharePlane: Record<string, Object> | null =
        inlineObj !== null ? asObj(inlineObj['share_plane']) : null;
      const inlineUpInfo: Record<string, Object> | null =
        inlineObj !== null ? asObj(inlineObj['up_info']) : null;
      const inlineAvatar: Record<string, Object> | null =
        inlineObj !== null ? asObj(inlineObj['avatar']) : null;
      const inlineArgs: Record<string, Object> | null =
        inlineObj !== null ? asObj(inlineObj['args']) : null;
      const aid: number = Math.floor(asNum(
        obj['param'] ??
        obj['aid'] ??
        (inlinePlayerArgs !== null ? inlinePlayerArgs['aid'] : undefined) ??
        (inlineSharePlane !== null ? inlineSharePlane['aid'] : undefined) ??
        (inlineArgs !== null ? inlineArgs['aid'] : undefined)
      ));
      const shareObj: Record<string, Object> | null = asObj(obj['share']);
      const shareVideo: Record<string, Object> | null = shareObj !== null ? asObj(shareObj['video']) : null;
      let rawBv: string = shareVideo !== null ? asStr(shareVideo['bvid']) : asStr(obj['bvid']);
      if (rawBv === '' && inlineSharePlane !== null) {
        rawBv = asStr(inlineSharePlane['bvid']);
      }
      const bvid: string = rawBv !== '' ? rawBv : (aid > 0 ? avToBv(aid) : '');
      if (bvid === '' && aid <= 0) {
        continue;
      }
      const dedupKey: string = bvid !== ''
        ? (bvid.startsWith('bv') || bvid.startsWith('BV') ? ('BV' + bvid.substring(2)) : bvid)
        : ('av_' + String(aid));
      if (seenVideoKeys.has(dedupKey)) {
        continue;
      }
      seenVideoKeys.add(dedupKey);
      const outerUri: string = asStr(obj['uri']);
      const innerUri: string = inlineObj !== null ? asStr(inlineObj['uri']) : '';
      const outerUriMeta: UriVideoMetaDecoded = decodeUriVideoMeta(outerUri);
      const innerUriMeta: UriVideoMetaDecoded = (innerUri !== '' && innerUri !== outerUri)
        ? decodeUriVideoMeta(innerUri)
        : { cid: 0 };
      const effWidth: number | undefined = outerUriMeta.width !== undefined ? outerUriMeta.width : innerUriMeta.width;
      const effHeight: number | undefined = outerUriMeta.height !== undefined ? outerUriMeta.height : innerUriMeta.height;
      let cid: number = shareVideo !== null ? Math.floor(asNum(shareVideo['cid'])) : Math.floor(asNum(obj['cid']));
      if (cid <= 0 && inlinePlayerArgs !== null) {
        cid = Math.floor(asNum(inlinePlayerArgs['cid']));
      }
      if (cid <= 0 && outerUriMeta.cid > 0) {
        cid = outerUriMeta.cid;
      }
      if (cid <= 0 && innerUriMeta.cid > 0) {
        cid = innerUriMeta.cid;
      }
      const videoKey: string = bvid !== '' ? bvid : String(aid);
      const rawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (bvid !== '' && rawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const isCharge: boolean = rawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      const cachedNotice: ContentNoticeInfo | null = bvid !== '' ? AiContentLabel.getCachedVideoNotice(bvid) : null;
      const effMsg: string = cachedNotice !== null ? cachedNotice.msg : '';
      const effLink: string = cachedNotice !== null ? cachedNotice.link : '';
      const viewCount: number = asNum(obj['play']) > 0
        ? Math.floor(asNum(obj['play']))
        : parseCountText(obj['view_content'] ?? (inlineObj !== null ? inlineObj['cover_left_text_1'] : undefined));
      let danmakuCount: number = Math.max(0, Math.floor(asNum(obj['danmaku'])));
      if (danmakuCount <= 0 && inlineObj !== null) {
        danmakuCount = parseCountText(inlineObj['cover_left_text_2']);
      }
      let appSearchPubdate: number = Math.max(0, Math.floor(asNum(obj['ptime'])));
      if (appSearchPubdate <= 0 && inlineObj !== null) {
        appSearchPubdate = parseInlineRelativePtime(asStr(inlineObj['desc']));
      }
      if (aid > 0 && appSearchPubdate > 0) {
        VideoPubdateCache.rememberSilent(aid, appSearchPubdate);
      }
      let durationSec: number = parseSearchDurationText(
        asStr(obj['duration']) !== ''
          ? asStr(obj['duration'])
          : (inlineObj !== null ? asStr(inlineObj['cover_right_text']) : '')
      );
      if (durationSec <= 0 && inlinePlayerArgs !== null) {
        durationSec = Math.max(0, Math.floor(asNum(inlinePlayerArgs['duration'])));
      }
      let rawAuthor: string = asStr(obj['author']);
      if (rawAuthor === '') {
        if (inlineUpInfo !== null && asStr(inlineUpInfo['name']) !== '') {
          rawAuthor = asStr(inlineUpInfo['name']);
        } else if (inlineAvatar !== null && asStr(inlineAvatar['text']) !== '') {
          rawAuthor = asStr(inlineAvatar['text']);
        } else if (inlineSharePlane !== null && asStr(inlineSharePlane['author']) !== '') {
          rawAuthor = asStr(inlineSharePlane['author']);
        } else if (inlineArgs !== null) {
          rawAuthor = asStr(inlineArgs['up_name'] ?? inlineArgs['author']);
        }
      }
      let ownerMid: number = Math.floor(asNum(obj['mid']));
      if (ownerMid <= 0) {
        ownerMid = Math.floor(asNum(
          (inlineUpInfo !== null ? inlineUpInfo['mid'] : undefined) ??
          (inlineAvatar !== null ? (inlineAvatar['up_id'] ?? inlineAvatar['mid']) : undefined) ??
          (inlineSharePlane !== null ? (inlineSharePlane['author_id'] ?? inlineSharePlane['mid']) : undefined) ??
          (inlineArgs !== null ? (inlineArgs['up_id'] ?? inlineArgs['mid']) : undefined)
        ));
      }
      let rawFace: string = asStr(obj['face']);
      if (rawFace === '') {
        if (inlineUpInfo !== null && asStr(inlineUpInfo['avatar'] ?? inlineUpInfo['face']) !== '') {
          rawFace = asStr(inlineUpInfo['avatar'] ?? inlineUpInfo['face']);
        } else if (inlineAvatar !== null) {
          rawFace = asStr(inlineAvatar['cover'] ?? inlineAvatar['face']);
        }
      }
      videos.push({
        id: 'sa_' + page + '_' + order + '_' + videoKey + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: cid,
        title: Format.stripHtml(
          asStr(obj['title']) !== ''
            ? asStr(obj['title'])
            : (inlineObj !== null && asStr(inlineObj['title']) !== ''
              ? asStr(inlineObj['title'])
              : (inlineSharePlane !== null ? asStr(inlineSharePlane['title']) : ''))
        ),
        cover: Format.imgUrl(
          asStr(obj['cover']) !== ''
            ? asStr(obj['cover'])
            : (inlineObj !== null && asStr(inlineObj['cover']) !== ''
              ? asStr(inlineObj['cover'])
              : (inlineSharePlane !== null ? asStr(inlineSharePlane['cover']) : '')),
          480
        ),
        ownerName: Format.stripHtml(rawAuthor),
        ownerMid: Math.max(0, ownerMid),
        ownerFace: Format.imgUrl(rawFace, 100),
        viewCount: viewCount,
        danmakuCount: danmakuCount,
        likeCount: 0,
        duration: durationSec,
        pubdate: appSearchPubdate,
        tname: '',
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        width: effWidth,
        height: effHeight,
        isChargeOnly: isCharge,
        argueMsg: effMsg !== '' ? effMsg : undefined,
        argueLink: effLink !== '' ? effLink : undefined,
        isAigc: AiContentLabel.isAiNotice(effMsg) ? true : undefined
      });
    }
    return {
      videos: videos,
      authors: authors,
      correctedKeyword: forceOriginal ? '' : correctedKeyword,
      hasMore: videos.length >= 8
    };
  }

  private static parseArticleSearchResponse(
    res: HttpJsonResult,
    page: number,
    pageSize: number
  ): SearchArticlesResult {
    if (!res.ok || res.raw === null) {
      return {
        items: [],
        ok: false,
        hasMore: false,
        totalCount: 0,
        rawCount: 0,
        rateLimited: false,
        error: res.message !== '' ? res.message : '搜索专栏失败'
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (isSearchArticleRateLimitedPayload(res.code, data)) {
      return {
        items: [],
        ok: false,
        hasMore: false,
        totalCount: 0,
        rawCount: 0,
        rateLimited: true,
        error: '请求过于频繁，请稍后重试'
      };
    }
    const rawList = data !== null ? data['result'] : undefined;
    const parsed: SearchArticleItem[] = [];
    let rawCount: number = 0;
    if (Array.isArray(rawList)) {
      rawCount = rawList.length;
      for (let i = 0; i < rawList.length; i++) {
        const ao: Record<string, Object> | null = asObj(rawList[i] as Object);
        if (ao === null) {
          continue;
        }
        const item: SearchArticleItem | null = parseSearchArticleItem(ao);
        if (item !== null) {
          parsed.push(item);
        }
      }
    }
    const filtered: SearchArticleItem[] = HomeFilterEngine.filterSearchArticles(parsed);
    const numResults: number = data !== null ? Math.max(0, Math.floor(asNum(data['numResults'], 0))) : 0;
    const numPages: number = data !== null ? Math.max(0, Math.floor(asNum(data['numPages'], 0))) : 0;
    const hasMore: boolean = detectSearchArticleHasMore(page, pageSize, rawCount, numPages, numResults);
    return {
      items: filtered,
      ok: true,
      hasMore: hasMore,
      totalCount: Math.max(filtered.length, numResults),
      rawCount: rawCount,
      rateLimited: false,
      error: ''
    };
  }

  /** 专栏（文章）独立搜索与分页/排序/分区筛选接口（对齐 B 站 Web 搜索 `search_type=article`） */
  static async searchArticles(
    keyword: string,
    page: number = 1,
    order: string = SEARCH_ARTICLE_ORDER_DEFAULT,
    categoryId: number = SEARCH_ARTICLE_CATEGORY_DEFAULT
  ): Promise<SearchArticlesResult> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return {
        items: [],
        ok: true,
        hasMore: false,
        totalCount: 0,
        rawCount: 0,
        rateLimited: false,
        error: ''
      };
    }
    const safePage: number = Math.max(1, Math.floor(page));
    const safeOrder: string = normalizeSearchArticleOrder(order);
    const safeCat: number = normalizeSearchArticleCategoryId(categoryId);
    const params: Record<string, string> = {
      'search_type': 'article',
      'keyword': kw,
      'page': String(safePage),
      'page_size': String(SEARCH_ARTICLE_PAGE_SIZE),
      'order': safeOrder,
      'category_id': String(safeCat)
    };
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/type',
      params,
      BiliFeedApi.buildWebSearchHeaders(kw)
    );
    return BiliFeedApi.parseArticleSearchResponse(res, safePage, SEARCH_ARTICLE_PAGE_SIZE);
  }

  /**
   * 轻量检索 UP 主账号（供「听视频」来源添加等单域场景复用，避免触发综合搜索多路并发请求）：
   * - 优先请求 Web WBI `/x/web-interface/wbi/search/type?search_type=bili_user`；
   * - 游客态遇风控或首屏结果为空时自动回退移动端 gRPC 搜索的作者卡片，并按关键词相关性排序。
   */
  static async searchUsers(keyword: string, page: number = 1, pageSize: number = 20): Promise<SearchUpItem[]> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return [];
    }
    await BiliHttp.ensureBuvid();
    const safePage: number = Math.max(1, Math.floor(page));
    const safeSize: number = Math.max(1, Math.min(30, Math.floor(pageSize)));
    const userKw: string = resolveBiliUserSearchKeyword(kw);
    const auxHeaders: Record<string, string> = BiliFeedApi.buildWebSearchHeaders(kw);
    const webUps: SearchUpItem[] = [];
    const uRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/type',
      {
        'search_type': 'bili_user',
        'keyword': userKw,
        'page': String(safePage),
        'page_size': String(safeSize)
      },
      auxHeaders
    );
    if (uRes.ok && uRes.raw !== null) {
      const uData: Record<string, Object> | null = asObj(uRes.raw['data']);
      const uList = uData !== null ? uData['result'] : undefined;
      if (Array.isArray(uList)) {
        for (let i = 0; i < uList.length; i++) {
          const uObj: Record<string, Object> | null = asObj(uList[i] as Object);
          if (uObj === null) {
            continue;
          }
          const mid: number = Math.floor(asNum(uObj['mid']));
          if (mid <= 0) {
            continue;
          }
          const ov: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(uObj);
          const verifyDesc: string = Format.stripHtml(ov.title).trim();
          const rawLive: Object | undefined = uObj['is_live'];
          const isLive: boolean = rawLive === true || Math.floor(asNum(rawLive, 0)) === 1;
          const roomId: number = Math.max(0, Math.floor(asNum(uObj['room_id'], 0)));
          const level: number = Math.max(0, Math.floor(asNum(uObj['level'], 0)));
          const rawUpuser: Object | undefined = uObj['is_upuser'];
          const isUpuser: boolean = rawUpuser === true || Math.floor(asNum(rawUpuser, 0)) === 1;
          webUps.push({
            mid: mid,
            uname: Format.stripHtml(asStr(uObj['uname'])),
            face: Format.imgUrl(asStr(uObj['upic']), 120),
            sign: asStr(uObj['usign']),
            fans: Math.max(0, Math.floor(asNum(uObj['fans']))),
            videos: Math.max(0, Math.floor(asNum(uObj['videos']))),
            officialVerify: ov.type >= 0 ? ov.type : undefined,
            officialDesc: verifyDesc !== '' ? verifyDesc : undefined,
            officialVerifyType: ov.type,
            officialVerifyDesc: verifyDesc,
            isLive: isLive && roomId > 0,
            roomId: roomId,
            level: level,
            isUpuser: isUpuser
          });
        }
      }
    }
    let primaryAuthors: SearchUpItem[] = [];
    if (safePage === 1 && webUps.length < 3) {
      try {
        const grpcRes: SearchAllGrpcDecoded | null = await BiliFeedApi.fetchSearchAllGrpc(kw, 0, 0, '', false);
        if (grpcRes !== null && grpcRes.authors.length > 0) {
          for (let i = 0; i < grpcRes.authors.length; i++) {
            primaryAuthors.push(BiliFeedApi.convertGrpcSearchAuthor(grpcRes.authors[i]));
          }
        }
      } catch (_ge) {
      }
    }
    let merged: SearchUpItem[] = mergeGrpcAuthorsIntoUps(primaryAuthors, webUps);
    if (merged.length > 1) {
      merged = sortSearchUpsByKeyword(merged, kw, (mid: number) => PrefsStore.getUpRemark(mid));
    }
    return merged;
  }

  static async searchAll(
    keyword: string,
    page: number = 1,
    order: string = 'totalrank',
    duration: number = 0,
    nextCursor: string = '',
    forceOriginal: boolean = false,
    articleOrder: string = SEARCH_ARTICLE_ORDER_DEFAULT,
    articleCategoryId: number = SEARCH_ARTICLE_CATEGORY_DEFAULT
  ): Promise<SearchResultBundle> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return {
        videos: [],
        ups: [],
        bangumis: [],
        lives: [],
        articles: [],
        articlesOk: false,
        articleHasMore: false,
        articleTotalCount: 0,
        error: '',
        hasMore: false
      };
    }

    const videos: VideoCardItem[] = [];
    const primaryAuthors: SearchUpItem[] = [];
    const primaryBangumis: BangumiCardItem[] = [];
    let correctedKeyword: string = '';
    let outNextCursor: string = '';
    let outHasMore: boolean = false;
    let outSource: string = 'web';
    let primaryOk: boolean = false;
    let webErrMsg: string = '';

    // 1. 优先走 B 站官方移动端 gRPC 综合搜索（具备自动纠错、实体消歧与高质相关性排序），
    //    `order=stow` 走官方 App REST `/x/v2/search`，异常时无缝降级 Web WBI 接口
    const grpcOrder: number = mapWebOrderToGrpcSearchOrder(order);
    if (grpcOrder >= 0 && (page === 1 || nextCursor !== '')) {
      const grpcRes: SearchAllGrpcDecoded | null = await BiliFeedApi.fetchSearchAllGrpc(
        kw, grpcOrder, duration, page === 1 ? '' : nextCursor, forceOriginal
      );
      if (grpcRes !== null) {
        const hasAnyContent: boolean =
          grpcRes.videos.length > 0 || grpcRes.authors.length > 0 || grpcRes.bangumis.length > 0;
        if (hasAnyContent || page > 1) {
          primaryOk = true;
          outSource = 'grpc';
          outNextCursor = grpcRes.nextCursor;
          outHasMore = grpcRes.nextCursor !== '' && grpcRes.videos.length > 0;
          if (!forceOriginal && grpcRes.correctedKeyword !== '') {
            correctedKeyword = grpcRes.correctedKeyword;
          }
          for (let i = 0; i < grpcRes.videos.length; i++) {
            videos.push(BiliFeedApi.convertGrpcSearchVideo(grpcRes.videos[i], 'sg_' + page + '_' + order, i));
          }
          if (page === 1) {
            for (let i = 0; i < grpcRes.authors.length; i++) {
              primaryAuthors.push(BiliFeedApi.convertGrpcSearchAuthor(grpcRes.authors[i]));
            }
            for (let i = 0; i < grpcRes.bangumis.length; i++) {
              primaryBangumis.push(BiliFeedApi.convertGrpcSearchBangumi(grpcRes.bangumis[i]));
            }
          }
        }
      }
    } else if (order === 'stow') {
      const appRes: AppRestSearchOutcome | null = await BiliFeedApi.fetchSearchAppRest(
        kw, page, 'stow', duration, forceOriginal
      );
      if (appRes !== null && (appRes.videos.length > 0 || appRes.authors.length > 0 || page > 1)) {
        primaryOk = true;
        outSource = 'app';
        outHasMore = appRes.hasMore;
        if (!forceOriginal && appRes.correctedKeyword !== '') {
          correctedKeyword = appRes.correctedKeyword;
        }
        for (let i = 0; i < appRes.videos.length; i++) {
          videos.push(appRes.videos[i]);
        }
        if (page === 1) {
          for (let i = 0; i < appRes.authors.length; i++) {
            primaryAuthors.push(appRes.authors[i]);
          }
        }
      }
    }

    if (!primaryOk) {
      const vParams: Record<string, string> = {
        'search_type': 'video',
        'keyword': kw,
        'page': String(page),
        'page_size': '20',
        'order': order
      };
      if (duration > 0) {
        vParams['duration'] = String(duration);
      }
      const vRes: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/web-interface/wbi/search/type',
        vParams,
        BiliFeedApi.buildWebSearchHeaders(kw)
      );
      if (vRes.ok && vRes.raw !== null) {
        const data: Record<string, Object> | null = asObj(vRes.raw['data']);
        const list = data !== null ? data['result'] : undefined;
        if (Array.isArray(list)) {
          for (let i = 0; i < list.length; i++) {
            const obj: Record<string, Object> | null = asObj(list[i] as Object);
            if (obj === null || !isValidWebSearchVideoRaw(obj)) {
              continue;
            }
            const item: VideoCardItem | null = parseStandardVideo(obj, 'sv_' + page + '_' + order, i);
            if (item !== null) {
              videos.push(item);
            }
          }
        }
        outHasMore = videos.length > 0;
      } else {
        webErrMsg = vRes.message !== '' ? vRes.message : '搜索失败';
      }
    }

    let ups: SearchUpItem[] = [];
    let bangumis: BangumiCardItem[] = [];
    const lives: VideoCardItem[] = [];
    let articles: SearchArticleItem[] = [];
    let articlesOk: boolean = false;
    let articleHasMore: boolean = false;
    let articleTotalCount: number = 0;
    if (page === 1) {
      const effectiveKw: string = (!forceOriginal && correctedKeyword !== '') ? correctedKeyword : kw;
      {
        const kw: string = effectiveKw;
        const auxHeaders: Record<string, string> = BiliFeedApi.buildWebSearchHeaders(kw);
        const userKw: string = resolveBiliUserSearchKeyword(kw);
        const safeArtOrder: string = normalizeSearchArticleOrder(articleOrder);
        const safeArtCat: number = normalizeSearchArticleCategoryId(articleCategoryId);
        const extraRes = await Promise.all([
          BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
            'search_type': 'bili_user', 'keyword': userKw, 'page': '1', 'page_size': '10'
          }, auxHeaders),
          BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
            'search_type': 'media_bangumi', 'keyword': kw, 'page': '1', 'page_size': '12'
          }, auxHeaders),
          BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
            'search_type': 'media_ft', 'keyword': kw, 'page': '1', 'page_size': '12'
          }, auxHeaders),
          BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
            'search_type': 'live_room', 'keyword': kw, 'page': '1', 'page_size': '12'
          }, auxHeaders),
          BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
            'search_type': 'article',
            'keyword': kw,
            'page': '1',
            'page_size': String(SEARCH_ARTICLE_PAGE_SIZE),
            'order': safeArtOrder,
            'category_id': String(safeArtCat)
          }, auxHeaders)
        ]);

        const webUps: SearchUpItem[] = [];
        const uRes: HttpJsonResult = extraRes[0];
        if (uRes.ok && uRes.raw !== null) {
          const uData: Record<string, Object> | null = asObj(uRes.raw['data']);
          const uList = uData !== null ? uData['result'] : undefined;
          if (Array.isArray(uList)) {
            for (let i = 0; i < uList.length; i++) {
              const uObj: Record<string, Object> | null = asObj(uList[i] as Object);
              if (uObj === null) {
                continue;
              }
              const mid: number = Math.floor(asNum(uObj['mid']));
              if (mid <= 0) {
                continue;
              }
              const ov: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(uObj);
              const verifyDesc: string = Format.stripHtml(ov.title).trim();
              const rawLive: Object | undefined = uObj['is_live'];
              const isLive: boolean = rawLive === true || Math.floor(asNum(rawLive, 0)) === 1;
              const roomId: number = Math.max(0, Math.floor(asNum(uObj['room_id'], 0)));
              const level: number = Math.max(0, Math.floor(asNum(uObj['level'], 0)));
              const rawUpuser: Object | undefined = uObj['is_upuser'];
              const isUpuser: boolean = rawUpuser === true || Math.floor(asNum(rawUpuser, 0)) === 1;
              webUps.push({
                mid: mid,
                uname: Format.stripHtml(asStr(uObj['uname'])),
                face: Format.imgUrl(asStr(uObj['upic']), 120),
                sign: asStr(uObj['usign']),
                fans: Math.max(0, Math.floor(asNum(uObj['fans']))),
                videos: Math.max(0, Math.floor(asNum(uObj['videos']))),
                officialVerify: ov.type >= 0 ? ov.type : undefined,
                officialDesc: verifyDesc !== '' ? verifyDesc : undefined,
                officialVerifyType: ov.type,
                officialVerifyDesc: verifyDesc,
                isLive: isLive && roomId > 0,
                roomId: roomId,
                level: level,
                isUpuser: isUpuser
              });
            }
          }
        }
        ups = mergeGrpcAuthorsIntoUps(primaryAuthors, webUps);
        if (ups.length > 1) {
          ups = sortSearchUpsByKeyword(ups, kw, (mid: number) => PrefsStore.getUpRemark(mid));
        }

        const webBangumis: BangumiCardItem[] = [];
        const seenSeasonIds: Set<number> = new Set<number>();
        const parseMediaResult = (mRes: HttpJsonResult, fallbackBadge: string): void => {
          if (!mRes.ok || mRes.raw === null) {
            return;
          }
          const mData: Record<string, Object> | null = asObj(mRes.raw['data']);
          const mList = mData !== null ? mData['result'] : undefined;
          if (!Array.isArray(mList)) {
            return;
          }
          for (let i = 0; i < mList.length; i++) {
            const bo: Record<string, Object> | null = asObj(mList[i] as Object);
            if (bo === null) {
              continue;
            }
            const sid: number = asNum(bo['season_id']);
            if (sid <= 0 || seenSeasonIds.has(sid)) {
              continue;
            }
            seenSeasonIds.add(sid);
            const mediaScore: Record<string, Object> | null = asObj(bo['media_score']);
            let firstEpId: number = 0;
            const rawEps = bo['eps'];
            if (Array.isArray(rawEps) && rawEps.length > 0) {
              const ep0: Record<string, Object> | null = asObj(rawEps[0] as Object);
              if (ep0 !== null) {
                firstEpId = asNum(ep0['id']);
              }
            }
            const typeName: string = asStr(bo['season_type_name']) !== '' ? asStr(bo['season_type_name']) : fallbackBadge;
            webBangumis.push({
              seasonId: sid,
              epId: firstEpId,
              title: Format.stripHtml(asStr(bo['title'])),
              cover: Format.imgUrl(asStr(bo['cover']), 480),
              badge: typeName,
              indexShow: asStr(bo['index_show']),
              score: mediaScore !== null && asNum(mediaScore['score']) > 0 ? String(asNum(mediaScore['score'])) : '',
              desc: Format.stripHtml(asStr(bo['desc'])),
              seasonTypeName: typeName
            });
          }
        };
        parseMediaResult(extraRes[1], '番剧');
        parseMediaResult(extraRes[2], '影视');
        bangumis = mergeUniqueSearchBangumis(primaryBangumis, webBangumis);
        if (bangumis.length > 1) {
          const kwLow: string = kw.toLowerCase();
          const matchRank = (title: string): number => {
            const tl: string = title.trim().toLowerCase();
            if (tl === kwLow) {
              return 0;
            }
            if (tl.startsWith(kwLow)) {
              return 1;
            }
            if (tl.indexOf(kwLow) >= 0) {
              return 2;
            }
            return 3;
          };
          bangumis.sort((a: BangumiCardItem, b: BangumiCardItem) => matchRank(a.title) - matchRank(b.title));
        }

        const lRes: HttpJsonResult = extraRes[3];
        if (lRes.ok && lRes.raw !== null) {
          const lData: Record<string, Object> | null = asObj(lRes.raw['data']);
          const lList = lData !== null ? lData['result'] : undefined;
          if (Array.isArray(lList)) {
            for (let i = 0; i < lList.length; i++) {
              const lo: Record<string, Object> | null = asObj(lList[i] as Object);
              if (lo === null) {
                continue;
              }
              const roomId: number = asNum(lo['roomid']);
              if (roomId <= 0) {
                continue;
              }
              lives.push({
                id: 'slive_' + roomId,
                bvid: '',
                aid: roomId,
                cid: roomId,
                title: Format.stripHtml(asStr(lo['title'])),
                cover: Format.imgUrl(asStr(lo['user_cover'] ?? lo['cover']), 640),
                ownerName: Format.stripHtml(asStr(lo['uname'])),
                ownerMid: asNum(lo['uid']),
                ownerFace: Format.imgUrl(asStr(lo['uface']), 100),
                viewCount: asNum(lo['online']),
                danmakuCount: 0,
                likeCount: 0,
                duration: 0,
                pubdate: 0,
                tname: asStr(lo['cate_name']),
                badgeText: '直播',
                isLive: true,
                roomId: roomId,
                progressSec: 0
              });
            }
          }
        }

        const artParsed: SearchArticlesResult = BiliFeedApi.parseArticleSearchResponse(
          extraRes[4],
          1,
          SEARCH_ARTICLE_PAGE_SIZE
        );
        articles = artParsed.items;
        articlesOk = artParsed.ok;
        articleHasMore = artParsed.hasMore;
        articleTotalCount = artParsed.totalCount;
      }
    }

    const filteredSearchVideos: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(videos, 'search');
    return {
      videos: filteredSearchVideos,
      ups: ups,
      bangumis: bangumis,
      lives: lives,
      articles: articles,
      articlesOk: articlesOk,
      articleHasMore: articleHasMore,
      articleTotalCount: articleTotalCount,
      error: !primaryOk && videos.length === 0 ? webErrMsg : '',
      nextCursor: outNextCursor,
      hasMore: outHasMore,
      correctedKeyword: correctedKeyword,
      source: outSource
    };
  }

  /** 专供「听」音频空间的站内搜索（优先移动端 gRPC 通道，支持限定音乐区 tids=3 或全站检索，异常回退 Web WBI 并过滤非视频项） */
  static async searchMusicVideos(
    keyword: string,
    page: number = 1,
    order: string = 'totalrank',
    tids: number = 3
  ): Promise<FeedResult> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return { items: [], error: '' };
    }
    const grpcOrder: number = mapWebOrderToGrpcSearchOrder(order);
    if (page === 1 && grpcOrder >= 0) {
      const grpcRes: SearchAllGrpcDecoded | null = await BiliFeedApi.fetchSearchAllGrpc(
        kw, grpcOrder, 0, '', false, tids > 0 ? String(tids) : ''
      );
      if (grpcRes !== null && grpcRes.videos.length > 0) {
        const gOut: VideoCardItem[] = [];
        for (let i = 0; i < grpcRes.videos.length; i++) {
          gOut.push(BiliFeedApi.convertGrpcSearchVideo(grpcRes.videos[i], 'msg_' + tids + '_' + page, i));
        }
        return { items: HomeFilterEngine.filterVideosForScope(gOut, 'search'), error: '' };
      }
    }
    const params: Record<string, string> = {
      'search_type': 'video',
      'keyword': kw,
      'page': String(Math.max(1, page)),
      'page_size': '20',
      'order': order
    };
    if (tids > 0) {
      params['tids'] = String(tids);
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/type',
      params,
      BiliFeedApi.buildWebSearchHeaders(kw)
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '搜索音频失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['result'] : undefined;
    const out: VideoCardItem[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const obj: Record<string, Object> | null = asObj(list[i] as Object);
        if (obj === null || !isValidWebSearchVideoRaw(obj)) {
          continue;
        }
        const item: VideoCardItem | null = parseStandardVideo(obj, 'msv_' + tids + '_' + page, i);
        if (item !== null) {
          out.push(item);
        }
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'search'), error: '' };
  }
}
