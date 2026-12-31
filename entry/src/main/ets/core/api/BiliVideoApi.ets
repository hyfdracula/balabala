import { AiContentLabel, ContentNoticeInfo } from '../../common/AiContentLabel';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { CommentMentionUser } from '../../common/CommentMentionHelper';
import { VideoPubdateCache } from '../../common/CoverPubTimePolicy';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  isAiGeneratedSubtitleTrack,
  normalizeSubtitleUrl,
  parseBiliSubtitleTrackMeta
} from '../../common/SubtitleTrackRules';
import {
  AiSummaryItem,
  CommentItem,
  LivePlayInfo,
  PlayStreamBundle,
  SubtitleCue,
  SubtitleTrackMeta,
  UploadedDynPic,
  VideoBgmTrack,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoShotInfo,
  VideoStaffMember,
  VideoStreamTrack,
  VideoViewPoint
} from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { bvToAv } from '../net/Md5';
import { mergeCastPlayCdnOrder } from '../net/MediaDownloadRules';
import { NetUtil } from '../net/NetUtil';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';
import {
  findMatchingSubtitleTrack,
  normalizeSubtitleCues
} from '../../feature/player/PlayerSubtitleRules';
import {
  asNum,
  asObj,
  asStr,
  parseDashTrack,
  parseSupportFormatCodecs,
  qualityLabelOf,
  resolveOnlineTotalFromData
} from './BiliApiJson';
import { BangumiUserStatus, BiliBangumiApi } from './BiliBangumiApi';
import { BiliCommentApi, CommentDialogPage, CommentFetchMeta, CommentThreadResult } from './BiliCommentApi';
import { BiliLiveApi } from './BiliLiveApi';
import { parseBgmTrackFromPlayerV2 } from './BiliMusicHelpers';
import {
  hasPlayableStreamBundleMedia,
  isPlayUrlRiskControlError,
  PlayUrlFailureSignal,
  resolvePlayUrlRetryDelayMs,
  shouldFallbackToClassicPlayUrl,
  shouldFallbackToGuestClassicPlayUrl,
  shouldFallbackToSimplifiedClassicDash,
  shouldRetryPlayUrlOnWbi
} from './PlayUrlResilienceRules';
import { extractStaffMids, parseVideoStaffList } from './BiliStaffHelper';
import {
  BiliVideoActionApi,
  DealFavoriteResult,
  SeasonSubscribeResult,
  VideoActionResult,
  VideoRelationState,
  WatchLaterActionResult
} from './BiliVideoActionApi';

export {
  isDolbyVisionCodec,
  isDolbyVisionQuality,
  isDolbyVisionTrack,
  isHdrCodec,
  isHdrQuality,
  isHdrTrack,
  qualityBadgeText,
  qualityLabelOf
} from './BiliApiJson';
export {
  BangumiUserStatus,
  BiliBangumiApi,
  formatBangumiDetailTitle,
  formatBangumiEpisodeTitle,
  isPureBangumiEpisodeNumber,
  resolveBangumiEpisodeUnit,
  resolveBangumiUnitByTypeLabel
} from './BiliBangumiApi';
export {
  BiliCommentApi,
  canViewSubDialog,
  CommentDialogPage,
  CommentFetchMeta,
  CommentThreadResult,
  resolveCommentDialogId
} from './BiliCommentApi';
export { BiliLiveApi, liveQualityLabelOf } from './BiliLiveApi';
export {
  BiliVideoActionApi,
  DealFavoriteResult,
  SeasonSubscribeResult,
  VideoActionResult,
  VideoRelationState,
  WatchLaterActionResult
} from './BiliVideoActionApi';

export interface PlayerV2Meta {
  subtitles: SubtitleTrackMeta[];
  viewPoints: VideoViewPoint[];
  bgmInfo?: VideoBgmTrack;
  lastPlayTimeMs?: number;
  lastPlayCid?: number;
  lastPlayCompleted?: boolean;
  is360?: boolean;
}

export interface SubtitleCueFetchResult {
  ok: boolean;
  statusCode: number;
  cues: SubtitleCue[];
  error: string;
}

export interface SubtitleCueRefreshFetchResult {
  res: SubtitleCueFetchResult;
  refreshedOfficialTracks: SubtitleTrackMeta[] | null;
  usedUrl: string;
}

/**
 * 视频详情、流媒体 PlayUrl（DASH + MP4 兜底 + 直播流）、互动（赞/币/收藏/三连/稍后再看）、
 * 评论区与楼中楼、以及 B 站官方 AI 视频总结接口。
 */
export interface CastStreamMeta {
  urls: string[];
  sizeBytes: number;
}

export class BiliVideoApi {
  static async fetchDetail(bvidOrAid: string): Promise<VideoDetailModel | null> {
    const clean: string = bvidOrAid.trim();
    const params: Record<string, string> = {};
    if (clean.startsWith('BV') || clean.startsWith('bv')) {
      params['bvid'] = clean;
    } else if (/^\d+$/.test(clean)) {
      params['aid'] = clean;
    } else {
      params['bvid'] = clean;
    }
    let res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/view',
      params
    );
    let d: Record<string, Object> | null = (res.ok && res.raw !== null) ? asObj(res.raw['data']) : null;
    if (d === null) {
      // WBI 详情接口偶发风控/签名抖动时静默回退经典 /x/web-interface/view，避免播放页与竖屏 Story 丢失评论/收藏等核心统计
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/web-interface/view',
        params
      );
      if (!res.ok || res.raw === null) {
        return null;
      }
      d = asObj(res.raw['data']);
      if (d === null) {
        return null;
      }
    }
    const owner: Record<string, Object> | null = asObj(d['owner']);
    const stat: Record<string, Object> | null = asObj(d['stat']);
    const pages: VideoPagePart[] = [];
    const rawPages = d['pages'];
    if (Array.isArray(rawPages)) {
      for (let i = 0; i < rawPages.length; i++) {
        const p: Record<string, Object> | null = asObj(rawPages[i] as Object);
        if (p !== null) {
          const rawFirstFrame: string = asStr(p['first_frame']);
          pages.push({
            cid: asNum(p['cid']),
            page: asNum(p['page'], i + 1),
            part: asStr(p['part']),
            duration: asNum(p['duration']),
            firstFrame: rawFirstFrame !== '' ? Format.imgUrl(rawFirstFrame, 480) : undefined
          });
        }
      }
    }
    const dim: Record<string, Object> | null = asObj(d['dimension']);
    let dimW: number = dim !== null ? asNum(dim['width']) : 0;
    let dimH: number = dim !== null ? asNum(dim['height']) : 0;
    const dimRotate: number = dim !== null ? asNum(dim['rotate']) : 0;
    if ((dimRotate === 1 || dimRotate === 90 || dimRotate === 270) && dimW > 0 && dimH > 0) {
      const tmp: number = dimW;
      dimW = dimH;
      dimH = tmp;
    }

    const detailBvid: string = asStr(d['bvid']);
    const isChargeVideo: boolean = ChargeContentLabel.detectFromRaw(d);
    const isChargePreview: boolean = isChargeVideo && d['is_upower_preview'] === true && d['is_upower_play'] !== true;
    const isChargeQa: boolean = isChargeVideo && (
      d['is_upower_exclusive_with_qa'] === true || asNum(d['is_upower_exclusive_with_qa']) === 1
    );
    if (detailBvid !== '') {
      ChargeContentLabel.rememberDefinitiveVideoCharge(detailBvid, isChargeVideo);
    }

    // 解析视频合集（ugc_season）全部剧集，对齐 PiliPlus 合集选集与连播（含充电专属 attribute 位掩码识别）
    let seasonId: number = 0;
    let seasonTitle: string = '';
    let seasonFavCount: number = 0;
    const seasonEps: VideoSeasonEpisode[] = [];
    const ugcSeason: Record<string, Object> | null = asObj(d['ugc_season']);
    if (ugcSeason !== null) {
      seasonId = asNum(ugcSeason['id']);
      seasonTitle = asStr(ugcSeason['title']);
      const ugcStat: Record<string, Object> | null = asObj(ugcSeason['stat']);
      if (ugcStat !== null) {
        seasonFavCount = Math.max(0, Math.floor(asNum(ugcStat['fav'])));
      }
      const sections = ugcSeason['sections'];
      if (Array.isArray(sections)) {
        for (let si = 0; si < sections.length; si++) {
          const sec: Record<string, Object> | null = asObj(sections[si] as Object);
          const eps = sec !== null ? sec['episodes'] : undefined;
          if (Array.isArray(eps)) {
            for (let ei = 0; ei < eps.length; ei++) {
              const ep: Record<string, Object> | null = asObj(eps[ei] as Object);
              if (ep === null) {
                continue;
              }
              const arc: Record<string, Object> | null = asObj(ep['arc']);
              const arcStat: Record<string, Object> | null = arc !== null ? asObj(arc['stat']) : null;
              const pageObj: Record<string, Object> | null = asObj(ep['page']);
              const epBvid: string = asStr(ep['bvid']);
              if (epBvid === '') {
                continue;
              }
              const rawEpCover: string = (arc !== null && asStr(arc['pic']) !== '')
                ? asStr(arc['pic'])
                : (asStr(ep['cover']) !== ''
                  ? asStr(ep['cover'])
                  : (asStr(ep['pic']) !== ''
                    ? asStr(ep['pic'])
                    : (pageObj !== null ? asStr(pageObj['first_frame']) : '')));
              const epHasAttr: boolean = ep['attribute'] !== undefined && ep['attribute'] !== null;
              const epIsCharge: boolean = ChargeContentLabel.isSeasonEpisodeCharge(ep) ||
                (epBvid === detailBvid && isChargeVideo);
              if (epHasAttr) {
                ChargeContentLabel.rememberDefinitiveVideoCharge(epBvid, epIsCharge);
              } else if (epIsCharge) {
                ChargeContentLabel.rememberVideoCharge(epBvid, true);
              }
              const rawEpBadge: string = asStr(ep['badge']);
              const epBadge: string = epIsCharge ? '充电专属' : rawEpBadge;
              seasonEps.push({
                bvid: epBvid,
                aid: asNum(ep['aid']),
                cid: asNum(ep['cid']),
                title: asStr(ep['title']),
                cover: rawEpCover !== '' ? Format.imgUrl(rawEpCover, 480) : '',
                duration: arc !== null ? asNum(arc['duration']) : (pageObj !== null ? asNum(pageObj['duration']) : 0),
                viewCount: arcStat !== null ? asNum(arcStat['view']) : 0,
                badge: epBadge !== '' ? epBadge : undefined,
                isChargeOnly: epIsCharge ? true : undefined
              });
            }
          }
        }
      }
    }

    const ownerMidNum: number = owner !== null ? asNum(owner['mid']) : 0;
    const ownerNameStr: string = owner !== null ? asStr(owner['name']) : '';
    const ownerFaceStr: string = owner !== null ? Format.imgUrl(asStr(owner['face']), 120) : '';
    const staffList: VideoStaffMember[] = parseVideoStaffList(
      d['staff'],
      { mid: ownerMidNum, name: ownerNameStr, face: ownerFaceStr },
      (rawFace: string): string => Format.imgUrl(rawFace, 120)
    );
    const staffMids: number[] = extractStaffMids(staffList);

    const rights: Record<string, Object> | null = asObj(d['rights']);
    const is360Video: boolean =
      (rights !== null && (rights['is_360'] === true || asNum(rights['is_360']) === 1)) ||
      d['is_360'] === true ||
      asNum(d['is_360']) === 1;
    const noticeInfo: ContentNoticeInfo = AiContentLabel.extractFromVideoRaw(d);
    const isAigcVideo: boolean =
      d['aigc'] === true ||
      d['is_aigc'] === true ||
      asNum(d['aigc']) === 1 ||
      asNum(d['is_aigc']) === 1 ||
      AiContentLabel.isAiNotice(noticeInfo.msg);
    if (detailBvid !== '' && noticeInfo.msg !== '') {
      AiContentLabel.rememberVideoNotice(detailBvid, noticeInfo.msg, noticeInfo.link);
    }

    const redirectUrl: string = asStr(d['redirect_url']);
    let redirectEpId: number = 0;
    let redirectSeasonId: number = 0;
    if (redirectUrl !== '') {
      const epM: RegExpMatchArray | null = redirectUrl.match(/(?:\/bangumi\/play\/ep|\/pgc\/season\/ep\/)(\d+)/i);
      if (epM !== null && epM.length > 1) {
        const v: number = Math.floor(Number(epM[1]));
        if (Number.isFinite(v) && v > 0) {
          redirectEpId = v;
        }
      }
      const ssM: RegExpMatchArray | null = redirectUrl.match(/(?:\/bangumi\/play\/ss|\/pgc\/season\/)(\d+)/i);
      if (ssM !== null && ssM.length > 1) {
        const v: number = Math.floor(Number(ssM[1]));
        if (Number.isFinite(v) && v > 0) {
          redirectSeasonId = v;
        }
      }
    }
    const rawSeasonIdNum: number = asNum(d['season_id']);
    if (redirectSeasonId <= 0 && rawSeasonIdNum > 0 && redirectUrl.toLowerCase().indexOf('bangumi') >= 0) {
      redirectSeasonId = Math.floor(rawSeasonIdNum);
    }

    let isBangumiVideo: boolean = false;
    let resolvedEpId: number = redirectEpId;
    let finalSeasonId: number = seasonId;
    let finalSeasonTitle: string = seasonTitle;
    let finalSeasonEps: VideoSeasonEpisode[] = seasonEps;
    let resolvedBangumiFollowed: boolean | undefined = undefined;
    if (redirectEpId > 0 || redirectSeasonId > 0) {
      const bgmDetail: VideoDetailModel | null = await BiliBangumiApi.fetchBangumiDetail(redirectSeasonId, redirectEpId);
      if (bgmDetail !== null && bgmDetail.seasonEpisodes !== undefined && bgmDetail.seasonEpisodes.length > 0) {
        isBangumiVideo = true;
        finalSeasonId = bgmDetail.seasonId ?? redirectSeasonId;
        finalSeasonTitle = bgmDetail.seasonTitle ?? '';
        finalSeasonEps = bgmDetail.seasonEpisodes;
        resolvedBangumiFollowed = bgmDetail.bangumiFollowed;
        if (resolvedEpId <= 0 && bgmDetail.epId !== undefined && bgmDetail.epId > 0) {
          resolvedEpId = bgmDetail.epId;
        }
      }
    }

    const detailAid: number = asNum(d['aid']);
    const detailPubdate: number = asNum(d['pubdate']);
    if (detailAid > 0 && detailPubdate > 0) {
      VideoPubdateCache.remember(detailAid, detailPubdate);
    }

    return {
      bvid: detailBvid,
      aid: detailAid,
      cid: asNum(d['cid']),
      title: asStr(d['title']),
      desc: asStr(d['desc']),
      cover: Format.imgUrl(asStr(d['pic']), 960),
      duration: asNum(d['duration']),
      pubdate: detailPubdate,
      tname: asStr(d['tname']) !== '' ? asStr(d['tname']) : asStr(d['tname_v2']),
      tid: asNum(d['tid']) > 0 ? asNum(d['tid']) : (asNum(d['tid_v2']) > 0 ? asNum(d['tid_v2']) : undefined),
      ownerMid: ownerMidNum,
      ownerName: ownerNameStr,
      ownerFace: ownerFaceStr,
      viewCount: stat !== null ? asNum(stat['view']) : 0,
      danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
      replyCount: stat !== null ? asNum(stat['reply']) : 0,
      favoriteCount: stat !== null ? asNum(stat['favorite']) : 0,
      coinCount: stat !== null ? asNum(stat['coin']) : 0,
      shareCount: stat !== null ? asNum(stat['share']) : 0,
      likeCount: stat !== null ? asNum(stat['like']) : 0,
      pages: pages,
      width: dimW,
      height: dimH,
      rotate: dimRotate,
      seasonId: finalSeasonId,
      seasonTitle: finalSeasonTitle,
      seasonEpisodes: finalSeasonEps,
      seasonFavCount: !isBangumiVideo && seasonFavCount > 0 ? seasonFavCount : undefined,
      isBangumi: isBangumiVideo ? true : undefined,
      epId: resolvedEpId > 0 ? resolvedEpId : undefined,
      bangumiFollowed: resolvedBangumiFollowed,
      redirectUrl: redirectUrl !== '' ? redirectUrl : undefined,
      staffMids: staffMids,
      staff: staffList.length > 0 ? staffList : undefined,
      is360: is360Video,
      argueMsg: noticeInfo.msg !== '' ? noticeInfo.msg : undefined,
      argueLink: noticeInfo.link !== '' ? noticeInfo.link : undefined,
      isAigc: isAigcVideo ? true : undefined,
      isChargeOnly: isChargeVideo ? true : undefined,
      isChargePreview: isChargePreview ? true : undefined,
      isChargeQa: isChargeQa ? true : undefined,
      copyright: asNum(d['copyright']) > 0 ? asNum(d['copyright']) : undefined
    };
  }

  private static sleepMs(ms: number): Promise<void> {
    const safeMs: number = Number.isFinite(ms) && ms > 0 ? Math.min(1000, Math.floor(ms)) : 0;
    if (safeMs <= 0) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => resolve(), safeMs);
    });
  }

  private static parsePlayUrlBundleFromData(d: Record<string, Object>, qn: number): PlayStreamBundle {
    const acceptQ: number[] = [];
    const rawAq = d['accept_quality'];
    if (Array.isArray(rawAq)) {
      for (let i = 0; i < rawAq.length; i++) {
        acceptQ.push(asNum(rawAq[i] as Object));
      }
    }
    const acceptDesc: string[] = [];
    const rawAd = d['accept_description'];
    if (Array.isArray(rawAd)) {
      for (let i = 0; i < rawAd.length; i++) {
        acceptDesc.push(asStr(rawAd[i] as Object));
      }
    }

    const dashVideos: VideoStreamTrack[] = [];
    const dashAudios: VideoStreamTrack[] = [];
    const dash: Record<string, Object> | null = asObj(d['dash']);
    if (dash !== null) {
      const vs = dash['video'];
      if (Array.isArray(vs)) {
        for (let i = 0; i < vs.length; i++) {
          const vo: Record<string, Object> | null = asObj(vs[i] as Object);
          if (vo !== null) {
            const t: VideoStreamTrack | null = parseDashTrack(vo);
            if (t !== null) {
              dashVideos.push(t);
            }
          }
        }
      }
      const as = dash['audio'];
      if (Array.isArray(as)) {
        for (let i = 0; i < as.length; i++) {
          const ao: Record<string, Object> | null = asObj(as[i] as Object);
          if (ao !== null) {
            const t: VideoStreamTrack | null = parseDashTrack(ao);
            if (t !== null) {
              dashAudios.push(t);
            }
          }
        }
      }
      // 解析 Hi-Res 无损 (30251) 与杜比全景声 (30250) 音频轨（供「听」模式与高品质音频播放使用）
      const flacObj: Record<string, Object> | null = asObj(dash['flac']);
      if (flacObj !== null) {
        const flacAudio: Record<string, Object> | null = asObj(flacObj['audio']);
        if (flacAudio !== null) {
          const ft: VideoStreamTrack | null = parseDashTrack(flacAudio);
          if (ft !== null) {
            if (ft.id <= 0) {
              ft.id = 30251;
              ft.label = qualityLabelOf(30251);
            }
            dashAudios.push(ft);
          }
        }
      }
      const dolbyObj: Record<string, Object> | null = asObj(dash['dolby']);
      if (dolbyObj !== null) {
        const rawDolby = dolbyObj['audio'];
        if (Array.isArray(rawDolby)) {
          for (let di = 0; di < rawDolby.length; di++) {
            const da: Record<string, Object> | null = asObj(rawDolby[di] as Object);
            if (da !== null) {
              const dt: VideoStreamTrack | null = parseDashTrack(da);
              if (dt !== null) {
                if (dt.id <= 0) {
                  dt.id = 30250;
                  dt.label = qualityLabelOf(30250);
                }
                dashAudios.push(dt);
              }
            }
          }
        } else {
          const daSingle: Record<string, Object> | null = asObj(rawDolby as Object);
          if (daSingle !== null) {
            const dt: VideoStreamTrack | null = parseDashTrack(daSingle);
            if (dt !== null) {
              if (dt.id <= 0) {
                dt.id = 30250;
                dt.label = qualityLabelOf(30250);
              }
              dashAudios.push(dt);
            }
          }
        }
      }
    }

    let durlUrl: string = '';
    const durl = d['durl'];
    if (Array.isArray(durl) && durl.length > 0) {
      const first: Record<string, Object> | null = asObj(durl[0] as Object);
      if (first !== null) {
        const backups: string[] = [];
        const rawBu = first['backup_url'];
        if (Array.isArray(rawBu)) {
          for (let bi = 0; bi < rawBu.length; bi++) {
            const s: string = asStr(rawBu[bi] as Object);
            if (s !== '') {
              backups.push(s);
            }
          }
        }
        const cfgCdn = PrefsStore.settings();
        durlUrl = NetUtil.pickCdnUrl(asStr(first['url']), backups, cfgCdn.cdnNode, cfgCdn.biliDirectTraffic, cfgCdn.customCdnHost);
      }
    }

    const rawTimelength: number = asNum(d['timelength']);
    const dashDurSec: number = dash !== null ? asNum(dash['duration']) : 0;
    const resolvedDurationMs: number = rawTimelength > 0 ? rawTimelength : (dashDurSec > 0 ? dashDurSec * 1000 : 0);
    const formatCodecs: Record<number, string[]> | undefined = parseSupportFormatCodecs(d['support_formats']);

    return {
      quality: asNum(d['quality'], qn),
      acceptQuality: acceptQ,
      acceptDescription: acceptDesc,
      durationMs: resolvedDurationMs,
      dashVideos: dashVideos,
      dashAudios: dashAudios,
      durlFallbackUrl: durlUrl,
      formatCodecs: formatCodecs
    };
  }

  static async fetchPlayUrl(bvid: string, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    const cleanBv: string = bvid.trim();
    const safeCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    if (cleanBv === '' || safeCid <= 0) {
      return null;
    }
    const reqParams: Record<string, string> = {
      'bvid': cleanBv,
      'cid': String(safeCid),
      'qn': String(qn),
      'fnval': '4048',
      'fnver': '0',
      'fourk': '1',
      'web_location': '1315873'
    };
    const isGuest: boolean = !BiliHttp.hasLoginCookie();
    if (isGuest && PrefsStore.settings().guest1080p) {
      reqParams['try_look'] = '1';
    }

    let firstOkEmptyData: Record<string, Object> | null = null;
    const extractPlayable = (res: HttpJsonResult): PlayStreamBundle | null => {
      if (!res.ok || res.raw === null) {
        return null;
      }
      const dObj: Record<string, Object> | null = asObj(res.raw['data']);
      if (dObj === null) {
        return null;
      }
      const parsed: PlayStreamBundle = BiliVideoApi.parsePlayUrlBundleFromData(dObj, qn);
      if (hasPlayableStreamBundleMedia(parsed.dashVideos.length, parsed.dashAudios.length, parsed.durlFallbackUrl)) {
        return parsed;
      }
      if (firstOkEmptyData === null) {
        firstOkEmptyData = dObj;
      }
      return null;
    };

    const buildFailSignal = (res: HttpJsonResult): PlayUrlFailureSignal => {
      return {
        ok: res.ok,
        statusCode: res.statusCode,
        code: res.code,
        hasData: false
      };
    };

    // 1. 首选 WBI 签名 DASH 接口（含 BiliHttp.getWbiJson 内部 -352/-412/-403/-400/HTTP 412 密钥刷新重试）
    let lastRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      reqParams
    );
    const primaryBundle: PlayStreamBundle | null = extractPlayable(lastRes);
    if (primaryBundle !== null) {
      return primaryBundle;
    }

    const netConnected: boolean = NetUtil.getCompactNetworkStatus().connected;
    let lastSignal: PlayUrlFailureSignal = buildFailSignal(lastRes);

    // 2. 命中瞬时限频 (-509/-799/429)、回源 5xx/-504 或传输层抖动 (statusCode=0) 时短退避重试一次 WBI
    if (shouldRetryPlayUrlOnWbi(lastSignal, netConnected)) {
      await BiliVideoApi.sleepMs(resolvePlayUrlRetryDelayMs(lastRes.code, lastRes.statusCode));
      const retryRes: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/player/wbi/playurl',
        reqParams
      );
      lastRes = retryRes;
      const retryBundle: PlayStreamBundle | null = extractPlayable(retryRes);
      if (retryBundle !== null) {
        DiagLog.record('PLAYER', 'playurl_wbi_retry_ok bv=' + cleanBv + ' cid=' + String(safeCid));
        return retryBundle;
      }
      lastSignal = buildFailSignal(retryRes);
    }

    // 3. WBI 仍失败且非明确业务终态 (-404/-10403 等) 时，回退经典非 WBI /x/player/playurl（保留登录态与高画质）
    if (shouldFallbackToClassicPlayUrl(lastSignal, netConnected)) {
      if (isPlayUrlRiskControlError(lastRes.code, lastRes.statusCode)) {
        await BiliVideoApi.sleepMs(resolvePlayUrlRetryDelayMs(lastRes.code, lastRes.statusCode));
      }
      const classicParams: Record<string, string> = {
        'bvid': cleanBv,
        'cid': String(safeCid),
        'qn': String(qn),
        'fnval': '4048',
        'fnver': '0',
        'fourk': '1'
      };
      if (isGuest && PrefsStore.settings().guest1080p) {
        classicParams['try_look'] = '1';
      }
      const classicRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        classicParams
      );
      lastRes = classicRes;
      const classicBundle: PlayStreamBundle | null = extractPlayable(classicRes);
      if (classicBundle !== null) {
        DiagLog.record('PLAYER', 'playurl_classic_fallback_ok bv=' + cleanBv + ' cid=' + String(safeCid));
        return classicBundle;
      }
      lastSignal = buildFailSignal(classicRes);
    }

    // 4. 针对高阶 qn (HDR/4K/8K) 或 fnval=4048 偶发空流壳 / -400，降级标准 DASH (fnval=16, qn<=80) 再试一次
    if (shouldFallbackToSimplifiedClassicDash(qn, false, lastRes.code, lastRes.statusCode, netConnected)) {
      const simpleParams: Record<string, string> = {
        'bvid': cleanBv,
        'cid': String(safeCid),
        'qn': String(Math.min(Math.max(16, qn), 80)),
        'fnval': '16',
        'fnver': '0'
      };
      if (isGuest && PrefsStore.settings().guest1080p) {
        simpleParams['try_look'] = '1';
      }
      const simpleRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        simpleParams
      );
      lastRes = simpleRes;
      const simpleBundle: PlayStreamBundle | null = extractPlayable(simpleRes);
      if (simpleBundle !== null) {
        DiagLog.record('PLAYER', 'playurl_simple_dash_ok bv=' + cleanBv + ' cid=' + String(safeCid));
        return simpleBundle;
      }
    }

    // 5. 登录态遭遇账号级风控 (-352/-412/HTTP 412) 时，剥离登录 Cookie 以 buvid 游客态经典接口保底起播
    if (shouldFallbackToGuestClassicPlayUrl(!isGuest, lastRes.code, lastRes.statusCode, netConnected)) {
      const guestClassicParams: Record<string, string> = {
        'bvid': cleanBv,
        'cid': String(safeCid),
        'qn': String(Math.min(Math.max(16, qn), 80)),
        'fnval': '4048',
        'fnver': '0',
        'try_look': '1'
      };
      const guestRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        guestClassicParams,
        { '__guest__': '1' }
      );
      const guestBundle: PlayStreamBundle | null = extractPlayable(guestRes);
      if (guestBundle !== null) {
        DiagLog.record('PLAYER', 'playurl_guest_fallback_ok bv=' + cleanBv + ' cid=' + String(safeCid));
        return guestBundle;
      }
    }

    // 6. 若曾拿到合法 200 data 但 DASH 与 durl 均为空，尝试 MP4 (fnval=1) 兜底；仍无有效媒体轨则返回 null 以便上层执行权威 cid 纠偏或离线兜底
    if (firstOkEmptyData !== null) {
      const emptyBundle: PlayStreamBundle = BiliVideoApi.parsePlayUrlBundleFromData(firstOkEmptyData, qn);
      const fallbackMp4: string = await BiliVideoApi.fetchDirectMp4Url(cleanBv, safeCid, qn);
      if (fallbackMp4 !== '') {
        emptyBundle.durlFallbackUrl = fallbackMp4;
        return emptyBundle;
      }
    }

    DiagLog.record('PLAYER', 'playurl_miss bv=' + cleanBv + ' cid=' + String(safeCid) +
      ' http=' + String(lastRes.statusCode) + ' code=' + String(lastRes.code));
    return null;
  }

  /**
   * 预热/预取任务返回空流后，播放页补发的一次主 playurl 解析（带短退避，避开瞬时风控/限频窗口）。
   */
  static async fetchPlayUrlAfterMiss(bvid: string, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    await BiliVideoApi.sleepMs(resolvePlayUrlRetryDelayMs(0, 0));
    return BiliVideoApi.fetchPlayUrl(bvid, cid, qn);
  }

  /** 拉取纯 MP4 可直播流（作为 AVPlayer 双重兜底与离线缓存源） */
  static async fetchDirectMp4Url(bvid: string, cid: number, qn: number = 64): Promise<string> {
    const urls: string[] = await BiliVideoApi.fetchCastPlayUrls(bvid, cid, qn, 0);
    return urls.length > 0 ? urls[0] : '';
  }

  /** 拉取适合电视投屏的单流 MP4 候选列表（兼容接口） */
  static async fetchCastPlayUrls(
    bvid: string,
    cid: number,
    qn: number = 80,
    epId: number = 0
  ): Promise<string[]> {
    const meta: CastStreamMeta = await BiliVideoApi.fetchCastPlayStream(bvid, cid, qn, epId);
    return meta.urls;
  }

  /**
   * 拉取适合电视投屏的单流 MP4 候选列表与文件精确字节大小（按 CDN 健康度排序，同时确保 B 站原签主备链始终位于前段）：
   * - 支持普通稿件（优先 html5 单流 MP4，失败回退标准 fnval=1 MP4）与番剧/影视 PGC（/pgc/player/web/playurl fnval=1）；
   * - 返回精确 sizeBytes 供 DLNA DIDL-Lite 与华为系统投播 mediaSize 使用，并保留完整主备链供 LanStreamProxy 自动故障转移。
   */
  static async fetchCastPlayStream(
    bvid: string,
    cid: number,
    qn: number = 80,
    epId: number = 0
  ): Promise<CastStreamMeta> {
    const cfgCdn = PrefsStore.settings();
    const parseDurlMeta = (d: Record<string, Object> | null): CastStreamMeta => {
      if (d === null) {
        return { urls: [], sizeBytes: 0 };
      }
      const durl = d['durl'];
      if (!Array.isArray(durl) || durl.length === 0) {
        return { urls: [], sizeBytes: 0 };
      }
      const first: Record<string, Object> | null = asObj(durl[0] as Object);
      if (first === null) {
        return { urls: [], sizeBytes: 0 };
      }
      const primary: string = asStr(first['url']);
      if (primary === '') {
        return { urls: [], sizeBytes: 0 };
      }
      const sizeBytes: number = Math.max(0, Math.floor(asNum(first['size'], 0)));
      const backups: string[] = [];
      const rawBu = first['backup_url'];
      if (Array.isArray(rawBu)) {
        for (let bi = 0; bi < rawBu.length; bi++) {
          const s: string = asStr(rawBu[bi] as Object);
          if (s !== '') {
            backups.push(s);
          }
        }
      }
      const ordered: string[] = NetUtil.buildOrderedCdnUrls(
        primary,
        backups,
        cfgCdn.cdnNode,
        cfgCdn.biliDirectTraffic,
        cfgCdn.customCdnHost
      );
      const directCell: boolean = cfgCdn.biliDirectTraffic && NetUtil.isCellular();
      const out: string[] = mergeCastPlayCdnOrder(ordered, primary, backups, directCell, 8);
      return { urls: out, sizeBytes: sizeBytes };
    };

    const cappedQn: number = Math.min(Math.max(16, qn), 80);

    // 1. 番剧 / 影视 PGC 优先请求 PGC 单流接口
    if (epId > 0) {
      const pgcParams: Record<string, string> = {
        'ep_id': String(epId),
        'qn': String(cappedQn),
        'fnval': '1',
        'fnver': '0'
      };
      if (cid > 0) {
        pgcParams['cid'] = String(cid);
      }
      const pgcRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/player/web/playurl', pgcParams);
      if (pgcRes.ok && pgcRes.raw !== null) {
        const pgcMeta: CastStreamMeta = parseDurlMeta(asObj(pgcRes.raw['result']));
        if (pgcMeta.urls.length > 0) {
          return pgcMeta;
        }
      }
    }

    if (bvid === '' || cid <= 0) {
      return { urls: [], sizeBytes: 0 };
    }

    // 2. 普通稿件优先 html5 高画质单流 MP4（广泛兼容各类 DLNA 电视与华为 Cast+）
    const html5Params: Record<string, string> = {
      'bvid': bvid,
      'cid': String(cid),
      'qn': String(cappedQn),
      'fnval': '1',
      'platform': 'html5',
      'high_quality': '1'
    };
    if (!BiliHttp.hasLoginCookie() && cfgCdn.guest1080p) {
      html5Params['try_look'] = '1';
    }
    const html5Res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      html5Params
    );
    if (html5Res.ok && html5Res.raw !== null) {
      const html5Meta: CastStreamMeta = parseDurlMeta(asObj(html5Res.raw['data']));
      if (html5Meta.urls.length > 0) {
        return html5Meta;
      }
    }
    const netConnectedCast: boolean = NetUtil.getCompactNetworkStatus().connected;
    let lastCastRes: HttpJsonResult = html5Res;
    if (shouldFallbackToClassicPlayUrl({
      ok: html5Res.ok,
      statusCode: html5Res.statusCode,
      code: html5Res.code,
      hasData: false
    }, netConnectedCast)) {
      const classicHtml5Res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        html5Params
      );
      lastCastRes = classicHtml5Res;
      if (classicHtml5Res.ok && classicHtml5Res.raw !== null) {
        const classicHtml5Meta: CastStreamMeta = parseDurlMeta(asObj(classicHtml5Res.raw['data']));
        if (classicHtml5Meta.urls.length > 0) {
          return classicHtml5Meta;
        }
      }
    }
    // 登录态账号凭据失效/风控（-101/-401/-403/-352/-412）时剥离 Cookie 以游客态保底解析单流 MP4
    if (shouldFallbackToGuestClassicPlayUrl(
      BiliHttp.hasLoginCookie(),
      lastCastRes.code,
      lastCastRes.statusCode,
      netConnectedCast
    )) {
      const guestHtml5Params: Record<string, string> = {
        'bvid': bvid,
        'cid': String(cid),
        'qn': String(cappedQn),
        'fnval': '1',
        'platform': 'html5',
        'high_quality': '1',
        'try_look': '1'
      };
      const guestHtml5Res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        guestHtml5Params,
        { '__guest__': '1' }
      );
      if (guestHtml5Res.ok && guestHtml5Res.raw !== null) {
        const guestHtml5Meta: CastStreamMeta = parseDurlMeta(asObj(guestHtml5Res.raw['data']));
        if (guestHtml5Meta.urls.length > 0) {
          return guestHtml5Meta;
        }
      }
    }

    // 3. 兜底：部分稿件在 platform=html5 下无 durl，回退标准 Web fnval=1 单流
    const stdMeta: CastStreamMeta = await BiliVideoApi.fetchStandardDurlStream(bvid, cid, Math.min(cappedQn, 64));
    if (stdMeta.urls.length > 0) {
      return stdMeta;
    }
    return { urls: [], sizeBytes: 0 };
  }

  /** 拉取标准 Web fnval=1 单流 MP4（不带 platform=html5，用于离线缓存 html5 链路 403/不可用时的二次兜底） */
  static async fetchStandardDurlStream(
    bvid: string,
    cid: number,
    qn: number = 64
  ): Promise<CastStreamMeta> {
    if (bvid === '' || cid <= 0) {
      return { urls: [], sizeBytes: 0 };
    }
    const cfgCdn = PrefsStore.settings();
    const cappedQn: number = Math.min(Math.max(16, qn), 80);
    const stdParams: Record<string, string> = {
      'bvid': bvid,
      'cid': String(cid),
      'qn': String(cappedQn),
      'fnval': '1',
      'fnver': '0'
    };
    if (!BiliHttp.hasLoginCookie() && cfgCdn.guest1080p) {
      stdParams['try_look'] = '1';
    }
    let stdRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      stdParams
    );
    if ((!stdRes.ok || stdRes.raw === null) && shouldFallbackToClassicPlayUrl({
      ok: stdRes.ok,
      statusCode: stdRes.statusCode,
      code: stdRes.code,
      hasData: false
    }, NetUtil.getCompactNetworkStatus().connected)) {
      stdRes = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        stdParams
      );
    }
    if ((!stdRes.ok || stdRes.raw === null) && shouldFallbackToGuestClassicPlayUrl(
      BiliHttp.hasLoginCookie(),
      stdRes.code,
      stdRes.statusCode,
      NetUtil.getCompactNetworkStatus().connected
    )) {
      const guestStdParams: Record<string, string> = {
        'bvid': bvid,
        'cid': String(cid),
        'qn': String(cappedQn),
        'fnval': '1',
        'fnver': '0',
        'try_look': '1'
      };
      stdRes = await BiliHttp.getJson(
        BILI_API_BASE + '/x/player/playurl',
        guestStdParams,
        { '__guest__': '1' }
      );
    }
    if (!stdRes.ok || stdRes.raw === null) {
      return { urls: [], sizeBytes: 0 };
    }
    const d: Record<string, Object> | null = asObj(stdRes.raw['data']);
    if (d === null) {
      return { urls: [], sizeBytes: 0 };
    }
    const durl = d['durl'];
    if (!Array.isArray(durl) || durl.length === 0) {
      return { urls: [], sizeBytes: 0 };
    }
    const first: Record<string, Object> | null = asObj(durl[0] as Object);
    if (first === null) {
      return { urls: [], sizeBytes: 0 };
    }
    const primary: string = asStr(first['url']);
    if (primary === '') {
      return { urls: [], sizeBytes: 0 };
    }
    const sizeBytes: number = Math.max(0, Math.floor(asNum(first['size'], 0)));
    const backups: string[] = [];
    const rawBu = first['backup_url'];
    if (Array.isArray(rawBu)) {
      for (let bi = 0; bi < rawBu.length; bi++) {
        const s: string = asStr(rawBu[bi] as Object);
        if (s !== '') {
          backups.push(s);
        }
      }
    }
    const ordered: string[] = NetUtil.buildOrderedCdnUrls(
      primary,
      backups,
      cfgCdn.cdnNode,
      cfgCdn.biliDirectTraffic,
      cfgCdn.customCdnHost
    );
    const directCell: boolean = cfgCdn.biliDirectTraffic && NetUtil.isCellular();
    const out: string[] = mergeCastPlayCdnOrder(ordered, primary, backups, directCell, 8);
    return { urls: out, sizeBytes: sizeBytes };
  }

  static async fetchRelated(bvid: string): Promise<VideoCardItem[]> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/archive/related',
      { 'bvid': bvid }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const list = res.raw['data'];
    if (!Array.isArray(list)) {
      return [];
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < list.length && out.length < 24; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const owner: Record<string, Object> | null = asObj(obj['owner']);
      const stat: Record<string, Object> | null = asObj(obj['stat']);
      const itemBvid: string = asStr(obj['bvid']);
      if (itemBvid === '') {
        continue;
      }
      const relNotice: ContentNoticeInfo = AiContentLabel.extractFromVideoRaw(obj);
      const cachedRelNotice: ContentNoticeInfo | null = relNotice.msg === ''
        ? AiContentLabel.getCachedVideoNotice(itemBvid)
        : null;
      const effRelMsg: string = relNotice.msg !== '' ? relNotice.msg : (cachedRelNotice !== null ? cachedRelNotice.msg : '');
      const effRelLink: string = relNotice.link !== '' ? relNotice.link : (cachedRelNotice !== null ? cachedRelNotice.link : '');
      if (relNotice.msg !== '') {
        AiContentLabel.rememberVideoNotice(itemBvid, relNotice.msg, relNotice.link);
      }
      const relRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (relRawCharge) {
        ChargeContentLabel.rememberVideoCharge(itemBvid, true);
      }
      const relIsCharge: boolean = relRawCharge || ChargeContentLabel.getCachedVideoCharge(itemBvid);
      out.push({
        id: 'rel_' + itemBvid + '_' + i,
        bvid: itemBvid,
        aid: asNum(obj['aid']),
        cid: asNum(obj['cid']),
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['pic']), 480),
        ownerName: owner !== null ? asStr(owner['name']) : '',
        ownerMid: owner !== null ? asNum(owner['mid']) : 0,
        ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 100) : '',
        viewCount: stat !== null ? asNum(stat['view']) : 0,
        danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
        likeCount: stat !== null ? asNum(stat['like']) : 0,
        replyCount: stat !== null && stat['reply'] !== undefined && stat['reply'] !== null
          ? Math.max(0, Math.floor(asNum(stat['reply'])))
          : undefined,
        favoriteCount: stat !== null && stat['favorite'] !== undefined && stat['favorite'] !== null
          ? Math.max(0, Math.floor(asNum(stat['favorite'])))
          : undefined,
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['pubdate']),
        tname: asStr(obj['tname']),
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isChargeOnly: relIsCharge,
        argueMsg: effRelMsg !== '' ? effRelMsg : undefined,
        argueLink: effRelLink !== '' ? effRelLink : undefined,
        isAigc: AiContentLabel.isAiNotice(effRelMsg) ? true : undefined
      });
    }
    return HomeFilterEngine.filterVideosForScope(out, 'related');
  }

  /** 拉取视频标签列表（点击标签可直达搜索） */
  static async fetchVideoTags(bvid: string): Promise<string[]> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/tag/archive/tags',
      { 'bvid': bvid }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const arr = res.raw['data'];
    if (!Array.isArray(arr)) {
      return [];
    }
    const out: string[] = [];
    for (let i = 0; i < arr.length && out.length < 12; i++) {
      const obj: Record<string, Object> | null = asObj(arr[i] as Object);
      if (obj !== null) {
        const name: string = asStr(obj['tag_name']);
        if (name !== '' && out.indexOf(name) < 0) {
          out.push(name);
        }
      }
    }
    return out;
  }

  /** 拉取当前实时在线观看人数 */
  static async fetchOnlineTotal(bvid: string, cid: number): Promise<string> {
    if (bvid === '' || cid <= 0) {
      return '';
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/player/online/total',
      { 'bvid': bvid, 'cid': String(cid) }
    );
    if (!res.ok || res.raw === null) {
      return '';
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    return resolveOnlineTotalFromData(d);
  }

  /** 拉取播放器 v2 元数据：多语言 CC / AI 外挂字幕轨 + UP 主分段章节（view_points） */
  static async fetchPlayerV2Meta(bvid: string, cid: number): Promise<PlayerV2Meta> {
    const empty: PlayerV2Meta = { subtitles: [], viewPoints: [] };
    if (bvid === '' || cid <= 0) {
      return empty;
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/v2',
      { 'bvid': bvid, 'cid': String(cid) }
    );
    if (!res.ok || res.raw === null) {
      return empty;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    if (d === null) {
      return empty;
    }
    const subs: SubtitleTrackMeta[] = [];
    const subWrap: Record<string, Object> | null = asObj(d['subtitle']);
    const rawSubs = subWrap !== null ? subWrap['subtitles'] : undefined;
    if (Array.isArray(rawSubs)) {
      for (let i = 0; i < rawSubs.length; i++) {
        const so: Record<string, Object> | null = asObj(rawSubs[i] as Object);
        const parsedSub: SubtitleTrackMeta | null = parseBiliSubtitleTrackMeta(so);
        if (parsedSub !== null) {
          subs.push(parsedSub);
        }
      }
    }

    const rawVp = d['view_points'];
    const typedChapters: VideoViewPoint[] = [];
    const allViewPoints: VideoViewPoint[] = [];
    if (Array.isArray(rawVp)) {
      for (let i = 0; i < rawVp.length; i++) {
        const vo: Record<string, Object> | null = asObj(rawVp[i] as Object);
        if (vo === null) {
          continue;
        }
        const fromSec: number = Math.max(0, Math.floor(asNum(vo['from'])));
        const rawTo: number = Math.floor(asNum(vo['to']));
        const toSec: number = rawTo >= fromSec ? rawTo : fromSec;
        const content: string = asStr(vo['content']).trim();
        const rawImg: string = asStr(vo['imgUrl']) !== ''
          ? asStr(vo['imgUrl'])
          : (asStr(vo['img_url']) !== '' ? asStr(vo['img_url']) : asStr(vo['img']));
        if (content !== '') {
          const item: VideoViewPoint = {
            fromSec: fromSec,
            toSec: toSec,
            content: content,
            imgUrl: Format.imgUrl(rawImg, 320)
          };
          allViewPoints.push(item);
          if (asNum(vo['type']) === 2) {
            typedChapters.push(item);
          }
        }
      }
    }
    const pickedVps: VideoViewPoint[] = typedChapters.length > 0 ? typedChapters : allViewPoints;
    pickedVps.sort((a: VideoViewPoint, b: VideoViewPoint) => a.fromSec - b.fromSec);
    const vps: VideoViewPoint[] = [];
    for (let i = 0; i < pickedVps.length; i++) {
      const cur: VideoViewPoint = pickedVps[i];
      if (vps.length > 0 && vps[vps.length - 1].fromSec === cur.fromSec) {
        continue;
      }
      vps.push(cur);
    }
    for (let i = 0; i < vps.length - 1; i++) {
      if (vps[i].toSec <= vps[i].fromSec && vps[i + 1].fromSec > vps[i].fromSec) {
        vps[i].toSec = vps[i + 1].fromSec;
      }
    }
    const hasLastPlayTime: boolean = d['last_play_time'] !== undefined && d['last_play_time'] !== null;
    const lastPlayTimeMs: number = hasLastPlayTime ? asNum(d['last_play_time'], 0) : 0;
    const lastPlayCompleted: boolean = hasLastPlayTime && lastPlayTimeMs < 0;
    const lastPlayCid: number = asNum(d['last_play_cid']);
    const opts: Record<string, Object> | null = asObj(d['options']);
    const is360Opt: boolean = opts !== null && (opts['is_360'] === true || asNum(opts['is_360']) === 1);
    const parsedBgm: VideoBgmTrack | null = parseBgmTrackFromPlayerV2(d['bgm_info'], asNum(d['aid']), cid);
    const subLans: string[] = [];
    for (let i = 0; i < subs.length; i++) {
      const tr: SubtitleTrackMeta = subs[i];
      subLans.push(
        tr.lan + '(' + tr.lanDoc +
        (isAiGeneratedSubtitleTrack(tr) ? ',AI' : ',CC') +
        ',t=' + String(tr.subtitleType ?? 0) +
        ',at=' + String(tr.aiType ?? 0) +
        ',as=' + String(tr.aiStatus ?? 0) + ')'
      );
    }
    DiagLog.record('PLAYER', 'v2 meta bvid=' + bvid + ' cid=' + String(cid) + ' subs=' + String(subs.length) +
      (subLans.length > 0 ? ('[' + subLans.join(',') + ']') : '') + ' vps=' + String(vps.length) +
      (parsedBgm !== null ? (' bgm=' + parsedBgm.musicId) : ''));
    return {
      subtitles: subs,
      viewPoints: vps,
      bgmInfo: parsedBgm !== null ? parsedBgm : undefined,
      lastPlayTimeMs: lastPlayTimeMs > 0 ? lastPlayTimeMs : 0,
      lastPlayCid: lastPlayCid > 0 ? lastPlayCid : 0,
      lastPlayCompleted: lastPlayCompleted ? true : undefined,
      is360: is360Opt
    };
  }

  /** 计算单条字幕轨的中文语言匹配优先级（0 表示非中文轨，分值越高越优先：人工简体 > 人工繁体 > AI 简体 > AI 繁体） */
  static chineseSubtitlePriority(track: SubtitleTrackMeta): number {
    const lan: string = track.lan.trim().toLowerCase();
    const doc: string = track.lanDoc.trim().toLowerCase();
    const isAi: boolean = isAiGeneratedSubtitleTrack(track);
    const isForeignLan: boolean =
      lan === 'ja' || lan === 'jp' || lan.startsWith('ja-') || lan.startsWith('ai-ja') ||
      lan === 'en' || lan.startsWith('en-') || lan.startsWith('ai-en') ||
      lan === 'ko' || lan.startsWith('ko-') || lan.startsWith('ai-ko') ||
      lan === 'fr' || lan.startsWith('fr-') || lan.startsWith('ai-fr') ||
      lan === 'de' || lan.startsWith('de-') || lan.startsWith('ai-de') ||
      lan === 'es' || lan.startsWith('es-') || lan.startsWith('ai-es') ||
      lan === 'ru' || lan.startsWith('ru-') || lan.startsWith('ai-ru');
    if (isForeignLan) {
      return 0;
    }
    const isZhLan: boolean =
      lan === 'zh' || lan === 'chs' || lan === 'cht' || lan === 'chi' ||
      lan.startsWith('zh-') || lan.startsWith('zh_') ||
      lan === 'ai-zh' || lan.startsWith('ai-zh-') || lan.startsWith('ai-zh_') ||
      lan.indexOf('-zh') >= 0 || lan.indexOf('_zh') >= 0;
    const isZhDoc: boolean =
      doc.indexOf('中文') >= 0 || doc.indexOf('简体') >= 0 || doc.indexOf('簡體') >= 0 ||
      doc.indexOf('繁体') >= 0 || doc.indexOf('繁體') >= 0 ||
      doc.indexOf('国语') >= 0 || doc.indexOf('國語') >= 0 ||
      doc.indexOf('汉语') >= 0 || doc.indexOf('漢語') >= 0 ||
      doc.indexOf('中英') >= 0;
    if (!isZhLan && !isZhDoc) {
      return 0;
    }
    const isHant: boolean =
      lan.indexOf('hant') >= 0 || lan.indexOf('hk') >= 0 || lan.indexOf('tw') >= 0 || lan === 'cht' ||
      doc.indexOf('繁体') >= 0 || doc.indexOf('繁體') >= 0 || doc.indexOf('香港') >= 0 || doc.indexOf('台湾') >= 0 || doc.indexOf('台灣') >= 0;
    const isHans: boolean =
      lan.indexOf('hans') >= 0 || lan.indexOf('zh-cn') >= 0 || lan === 'zh' || lan === 'chs' || lan === 'ai-zh' ||
      doc.indexOf('简体') >= 0 || doc.indexOf('簡體') >= 0 || doc.indexOf('中国') >= 0;
    if (!isAi) {
      if (isHans && !isHant) {
        return 100;
      }
      if (isHant) {
        return 85;
      }
      return 90;
    }
    if (isHans && !isHant) {
      return 70;
    }
    if (isHant) {
      return 60;
    }
    return 65;
  }

  /** 在字幕轨道列表中挑选优先级最高的中文字幕轨索引，不存在中文轨时返回 -1 */
  static pickChineseSubtitleIndex(tracks: SubtitleTrackMeta[]): number {
    let bestIdx: number = -1;
    let bestScore: number = 0;
    for (let i = 0; i < tracks.length; i++) {
      const score: number = BiliVideoApi.chineseSubtitlePriority(tracks[i]);
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  /**
   * 按用户设置的自动字幕选择偏好挑选应自动挂载的主字幕轨索引（返回 -1 表示不自动挂载）：
   * - 'manual'：永不自动挂载
   * - 'first'：自动挂载接口返回的首条轨道
   * - 'zh_fallback'：优先中文轨，无中文轨时回退首轨
   * - 'zh'（默认）：优先中文轨，无中文轨时不自动挂载日语/英语等外语轨，避免中文视频误挂外语主字幕
   */
  static pickAutoSubtitleIndex(tracks: SubtitleTrackMeta[], pref: string): number {
    if (tracks.length === 0 || pref === 'manual') {
      return -1;
    }
    if (pref === 'first') {
      return 0;
    }
    const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(tracks);
    if (pref === 'zh_fallback') {
      return zhIdx >= 0 ? zhIdx : 0;
    }
    return zhIdx;
  }

  /** 当视频未配置官方 view_points 时，严格解析简介中的逐行时间戳章节（如 00:00 开场 / 03:20 实测）作为兜底分段 */
  static parseDescChapters(desc: string, durationSec: number): VideoViewPoint[] {
    if (desc === '') {
      return [];
    }
    const lines: string[] = desc.split(/\r?\n/);
    const re: RegExp = /^(?:[-•·*\u2605\u2606\u25b6\u25b7\u25cf\u25cb\[\]【】()（）\s]*)?(\d{1,2}:\d{2}(?::\d{2})?)\s*[\]】)）]?\s*[-—–:：·|]*\s*(.+)$/;
    const parsed: VideoViewPoint[] = [];
    let lastSec: number = -1;
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line === '' || line.length > 140) {
        continue;
      }
      const m: RegExpExecArray | null = re.exec(line);
      if (m === null) {
        continue;
      }
      const timeStr: string = m[1];
      const title: string = m[2].trim();
      if (title === '' || title.length > 80) {
        continue;
      }
      const parts: string[] = timeStr.split(':');
      let sec: number = -1;
      if (parts.length === 2) {
        const mm: number = parseInt(parts[0], 10);
        const ss: number = parseInt(parts[1], 10);
        if (Number.isFinite(mm) && Number.isFinite(ss) && mm >= 0 && ss >= 0 && ss < 60) {
          sec = mm * 60 + ss;
        }
      } else if (parts.length === 3) {
        const hh: number = parseInt(parts[0], 10);
        const mm: number = parseInt(parts[1], 10);
        const ss: number = parseInt(parts[2], 10);
        if (Number.isFinite(hh) && Number.isFinite(mm) && Number.isFinite(ss) &&
          hh >= 0 && mm >= 0 && mm < 60 && ss >= 0 && ss < 60) {
          sec = hh * 3600 + mm * 60 + ss;
        }
      }
      if (sec < 0 || (durationSec > 0 && sec >= durationSec)) {
        continue;
      }
      if (sec <= lastSec) {
        // 非递增时间点说明并非连续章节目录，避免把正文里的日期/直播时间误识别为章节
        return [];
      }
      lastSec = sec;
      parsed.push({
        fromSec: sec,
        toSec: sec,
        content: title,
        imgUrl: ''
      });
    }
    if (parsed.length < 2) {
      return [];
    }
    for (let i = 0; i < parsed.length; i++) {
      if (i + 1 < parsed.length) {
        parsed[i].toSec = parsed[i + 1].fromSec;
      } else {
        parsed[i].toSec = durationSec > parsed[i].fromSec ? durationSec : parsed[i].fromSec;
      }
    }
    return parsed;
  }

  /** 拉取指定 CC / AI 字幕轨道的时间轴文本（含请求成功/失败状态，用于签名过期刷新重拉与诚实提示） */
  static async fetchSubtitleCuesDetailed(url: string): Promise<SubtitleCueFetchResult> {
    const normalizedUrl: string = normalizeSubtitleUrl(url);
    if (normalizedUrl === '') {
      return { ok: false, statusCode: 0, cues: [], error: '字幕链接为空' };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(normalizedUrl, {});
    if (!res.ok || res.raw === null) {
      const errMsg: string = res.message !== '' ? res.message : '字幕加载失败';
      DiagLog.record('PLAYER', 'subtitle fetch fail status=' + String(res.statusCode) +
        ' err=' + errMsg + ' url=' + DiagLog.cleanUrl(normalizedUrl));
      return {
        ok: false,
        statusCode: res.statusCode,
        cues: [],
        error: errMsg
      };
    }
    const body = res.raw['body'];
    if (!Array.isArray(body)) {
      return { ok: true, statusCode: res.statusCode, cues: [], error: '' };
    }
    const rawCues: SubtitleCue[] = [];
    for (let i = 0; i < body.length; i++) {
      const co: Record<string, Object> | null = asObj(body[i] as Object);
      if (co === null) {
        continue;
      }
      const text: string = asStr(co['content']).trim();
      if (text !== '') {
        rawCues.push({
          fromSec: asNum(co['from']),
          toSec: asNum(co['to']),
          content: text
        });
      }
    }
    return {
      ok: true,
      statusCode: res.statusCode,
      cues: normalizeSubtitleCues(rawCues),
      error: ''
    };
  }

  /** 拉取指定 CC / AI 字幕轨道的时间轴文本（失败时自动刷新一次 player/wbi/v2 获取新鲜签名 URL 重试） */
  static async fetchSubtitleCuesWithRefresh(
    bvid: string,
    cid: number,
    track: SubtitleTrackMeta
  ): Promise<SubtitleCueRefreshFetchResult> {
    const firstUrl: string = normalizeSubtitleUrl(track.url);
    const firstRes: SubtitleCueFetchResult = await BiliVideoApi.fetchSubtitleCuesDetailed(firstUrl);
    if (firstRes.ok || bvid === '' || cid <= 0) {
      return { res: firstRes, refreshedOfficialTracks: null, usedUrl: firstUrl };
    }
    const freshMeta: PlayerV2Meta = await BiliVideoApi.fetchPlayerV2Meta(bvid, cid);
    if (freshMeta.subtitles.length === 0) {
      return { res: firstRes, refreshedOfficialTracks: null, usedUrl: firstUrl };
    }
    const matched: SubtitleTrackMeta | null = findMatchingSubtitleTrack(freshMeta.subtitles, track);
    if (matched === null || matched.url === '') {
      return { res: firstRes, refreshedOfficialTracks: freshMeta.subtitles, usedUrl: firstUrl };
    }
    const retryUrl: string = normalizeSubtitleUrl(matched.url);
    const retryRes: SubtitleCueFetchResult = await BiliVideoApi.fetchSubtitleCuesDetailed(retryUrl);
    return {
      res: retryRes,
      refreshedOfficialTracks: freshMeta.subtitles,
      usedUrl: retryUrl
    };
  }

  /** 拉取指定 CC / AI 字幕轨道的时间轴文本 */
  static async fetchSubtitleCuesByUrl(url: string): Promise<SubtitleCue[]> {
    const res: SubtitleCueFetchResult = await BiliVideoApi.fetchSubtitleCuesDetailed(url);
    return res.cues;
  }

  /** 拉取 B 站官方高能进度条曲线（PBP，兼容新版 r=loader 封装与旧版直出结构） */
  static async fetchHighEnergy(cid: number, aid: number = 0, bvid: string = ''): Promise<VideoHighEnergy | null> {
    if (cid <= 0) {
      return null;
    }
    let effectiveAid: number = aid > 0 ? Math.floor(aid) : 0;
    if (effectiveAid <= 0 && bvid !== '') {
      effectiveAid = bvToAv(bvid);
    }
    const params: Record<string, string> = { 'cid': String(cid) };
    if (effectiveAid > 0) {
      params['r'] = 'loader';
      params['aid'] = String(effectiveAid);
      if (bvid !== '') {
        params['bvid'] = bvid;
      }
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://bvc.bilivideo.com/pbp/data',
      params
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    // 新版 r=loader 返回 { modules: [{ name: 'pbp', params: { data: { step_sec, events: { default: [...] } } } }] }
    let pbpData: Record<string, Object> | null = res.raw;
    const rawModules = res.raw['modules'];
    if (Array.isArray(rawModules)) {
      pbpData = null;
      for (let i = 0; i < rawModules.length; i++) {
        const mod: Record<string, Object> | null = asObj(rawModules[i] as Object);
        if (mod !== null && asStr(mod['name']) === 'pbp') {
          const modParams: Record<string, Object> | null = asObj(mod['params']);
          const innerData: Record<string, Object> | null = modParams !== null ? asObj(modParams['data']) : null;
          if (innerData !== null) {
            pbpData = innerData;
          }
          break;
        }
      }
    }
    if (pbpData === null) {
      return null;
    }
    const stepSec: number = asNum(pbpData['step_sec'], 0);
    if (!Number.isFinite(stepSec) || stepSec <= 0) {
      return null;
    }
    const eventsWrap: Record<string, Object> | null = asObj(pbpData['events']);
    const rawDefault = eventsWrap !== null ? eventsWrap['default'] : undefined;
    if (!Array.isArray(rawDefault) || rawDefault.length < 4) {
      return null;
    }
    const vals: number[] = [];
    let maxV: number = 0;
    for (let i = 0; i < rawDefault.length; i++) {
      const v: number = Math.max(0, asNum(rawDefault[i] as Object, 0));
      vals.push(v);
      if (v > maxV) {
        maxV = v;
      }
    }
    if (maxV <= 0) {
      return null;
    }
    // 归一化至 0..1 区间，便于按 stepSec 与真实时长精确重采样
    const norm: number[] = [];
    for (let i = 0; i < vals.length; i++) {
      norm.push(vals[i] / maxV);
    }
    return {
      stepSec: stepSec,
      events: norm,
      source: 'pbp'
    };
  }

  /** 拉取拖动进度条缩略图雪碧图元数据（videoshot），兼容无 cid 极速首开与仅返回 pvdata.bin 的稿件 */
  static async fetchVideoShot(bvid: string, cid: number): Promise<VideoShotInfo | null> {
    if (bvid === '') {
      return null;
    }
    const params: Record<string, string> = { 'bvid': bvid, 'index': '1' };
    if (cid > 0) {
      params['cid'] = String(cid);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/player/videoshot',
      params
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    if (d === null) {
      return null;
    }
    const rawImgs = d['image'];
    const imgs: string[] = [];
    if (Array.isArray(rawImgs)) {
      for (let i = 0; i < rawImgs.length; i++) {
        let u: string = asStr(rawImgs[i] as Object);
        if (u.startsWith('//')) {
          u = 'https:' + u;
        } else if (u.startsWith('http://')) {
          u = 'https://' + u.substring(7);
        }
        if (u !== '') {
          imgs.push(u);
        }
      }
    }
    let pvDataUrl: string = asStr(d['pvdata']);
    if (pvDataUrl.startsWith('//')) {
      pvDataUrl = 'https:' + pvDataUrl;
    } else if (pvDataUrl.startsWith('http://')) {
      pvDataUrl = 'https://' + pvDataUrl.substring(7);
    }
    const rawIdx = d['index'];
    const idxSec: number[] = [];
    if (Array.isArray(rawIdx)) {
      for (let i = 0; i < rawIdx.length; i++) {
        idxSec.push(asNum(rawIdx[i] as Object, 0));
      }
    }
    if (imgs.length > 0 && idxSec.length === 0 && pvDataUrl !== '') {
      const pvRes: HttpBytesResult = await BiliHttp.getBytes(pvDataUrl, { '__guest__': '1' });
      if (pvRes.ok && pvRes.data !== null && pvRes.data.byteLength >= 2) {
        const bytes: Uint8Array = new Uint8Array(pvRes.data);
        for (let i = 0; i + 1 < bytes.length; i += 2) {
          idxSec.push((bytes[i] << 8) | bytes[i + 1]);
        }
      }
    }
    // B 站 /x/player/videoshot?index=1 首项为与 pvdata.bin 头部 0x0000 对应的 0 哨兵位，
    // [0, 0, t1, t2, ...] 共 N+1 项实际对应雪碧图中的 N 帧（0..N-1），剔除首项避免错位与末尾黑帧。
    if (idxSec.length >= 2 && idxSec[0] === 0 && idxSec[1] === 0) {
      idxSec.shift();
    }
    if (imgs.length === 0 || idxSec.length === 0) {
      return null;
    }
    const xLenRaw: number = Math.floor(asNum(d['img_x_len'], 10));
    const yLenRaw: number = Math.floor(asNum(d['img_y_len'], 10));
    const xSizeRaw: number = Math.floor(asNum(d['img_x_size'], 160));
    const ySizeRaw: number = Math.floor(asNum(d['img_y_size'], 90));
    return {
      pvData: pvDataUrl,
      imgXLen: xLenRaw > 0 ? xLenRaw : 10,
      imgYLen: yLenRaw > 0 ? yLenRaw : 10,
      imgXSize: xSizeRaw > 0 ? xSizeRaw : 160,
      imgYSize: ySizeRaw > 0 ? ySizeRaw : 90,
      images: imgs,
      indexSec: idxSec
    };
  }

  // ===================== Domain Delegates: Live =====================

  static async fetchLivePlayInfo(roomId: number, qn: number = 150): Promise<LivePlayInfo> {
    return await BiliLiveApi.fetchLivePlayInfo(roomId, qn);
  }

  static async fetchLivePlayUrl(roomId: number, qn: number = 150, preferHls: boolean = false): Promise<string> {
    return await BiliLiveApi.fetchLivePlayUrl(roomId, qn, preferHls);
  }

  static async fetchLiveCastUrls(roomId: number, qn: number = 150, preferHls: boolean = true): Promise<string[]> {
    return await BiliLiveApi.fetchLiveCastUrls(roomId, qn, preferHls);
  }

  // ===================== Domain Delegates: Video Actions & AI Summary =====================

  static async fetchVideoRelation(bvid: string, aid: number = 0): Promise<VideoRelationState | null> {
    return await BiliVideoActionApi.fetchVideoRelation(bvid, aid);
  }

  static async likeVideoDetailed(bvid: string, like: boolean, aid: number = 0): Promise<VideoActionResult> {
    return await BiliVideoActionApi.likeVideoDetailed(bvid, like, aid);
  }

  static async likeVideo(bvid: string, like: boolean, aid: number = 0): Promise<boolean> {
    return await BiliVideoActionApi.likeVideo(bvid, like, aid);
  }

  static async coinVideoDetailed(
    bvid: string,
    multiply: number = 1,
    aid: number = 0,
    selectLike: boolean = true
  ): Promise<VideoActionResult> {
    return await BiliVideoActionApi.coinVideoDetailed(bvid, multiply, aid, selectLike);
  }

  static async coinVideo(bvid: string, multiply: number = 1, aid: number = 0): Promise<boolean> {
    return await BiliVideoActionApi.coinVideo(bvid, multiply, aid);
  }

  static async tripleVideoDetailed(bvid: string, aid: number = 0): Promise<VideoActionResult> {
    return await BiliVideoActionApi.tripleVideoDetailed(bvid, aid);
  }

  static async tripleVideo(bvid: string, aid: number = 0): Promise<boolean> {
    return await BiliVideoActionApi.tripleVideo(bvid, aid);
  }

  static async addWatchLaterDetailed(bvid: string, aid: number = 0): Promise<WatchLaterActionResult> {
    return await BiliVideoActionApi.addWatchLaterDetailed(bvid, aid);
  }

  static async removeWatchLaterDetailed(bvid: string, aid: number = 0): Promise<WatchLaterActionResult> {
    return await BiliVideoActionApi.removeWatchLaterDetailed(bvid, aid);
  }

  static async addWatchLater(bvid: string, aid: number = 0): Promise<boolean> {
    return await BiliVideoActionApi.addWatchLater(bvid, aid);
  }

  static async favoriteVideo(aid: number, addMediaId: number, remove: boolean = false): Promise<boolean> {
    return await BiliVideoActionApi.favoriteVideo(aid, addMediaId, remove);
  }

  static async dealFavoriteFoldersDetailed(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<DealFavoriteResult> {
    return await BiliVideoActionApi.dealFavoriteFoldersDetailed(aid, addMediaIds, delMediaIds);
  }

  static async dealFavoriteFolders(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<boolean> {
    return await BiliVideoActionApi.dealFavoriteFolders(aid, addMediaIds, delMediaIds);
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

  static async reportShare(bvid: string, aid: number): Promise<number> {
    return await BiliVideoActionApi.reportShare(bvid, aid);
  }

  static async reportHeartbeat(
    bvid: string,
    cid: number,
    playedSec: number,
    durationSec: number = 0,
    trackId: string = ''
  ): Promise<void> {
    return await BiliVideoActionApi.reportHeartbeat(bvid, cid, playedSec, durationSec, trackId);
  }

  static async fetchBiliAiSummary(
    bvid: string,
    cid: number,
    upMid: number,
    title: string,
    cover: string
  ): Promise<AiSummaryItem | null> {
    return await BiliVideoActionApi.fetchBiliAiSummary(bvid, cid, upMid, title, cover);
  }

  // ===================== Domain Delegates: Comments =====================

  static get lastCommentError(): string {
    return BiliCommentApi.lastCommentError;
  }

  static set lastCommentError(v: string) {
    BiliCommentApi.lastCommentError = v;
  }

  static get lastPostedComment(): CommentItem | null {
    return BiliCommentApi.lastPostedComment;
  }

  static set lastPostedComment(v: CommentItem | null) {
    BiliCommentApi.lastPostedComment = v;
  }

  static getLastCommentFetchMeta(oid: string, type: number = 1, sort?: number): CommentFetchMeta {
    return BiliCommentApi.getLastCommentFetchMeta(oid, type, sort);
  }

  static async fetchComments(
    oid: string,
    type: number = 1,
    page: number = 1,
    sort: number = 3,
    fallbackUpMid: number = 0,
    extraUpMids?: number[],
    seekRpid: string = ''
  ): Promise<CommentItem[]> {
    return await BiliCommentApi.fetchComments(oid, type, page, sort, fallbackUpMid, extraUpMids, seekRpid);
  }

  static async fetchCommentThread(
    oid: string,
    type: number,
    rootRpid: string,
    targetRpid: string = '',
    fallbackUpMid: number = 0,
    extraUpMids?: number[]
  ): Promise<CommentThreadResult> {
    return await BiliCommentApi.fetchCommentThread(oid, type, rootRpid, targetRpid, fallbackUpMid, extraUpMids);
  }

  static async fetchSubComments(
    oid: string,
    type: number,
    rootRpid: string,
    page: number = 1,
    fallbackUpMid: number = 0,
    extraUpMids?: number[],
    sortOverride?: number,
    anchorRpid: string = ''
  ): Promise<CommentItem[]> {
    return await BiliCommentApi.fetchSubComments(oid, type, rootRpid, page, fallbackUpMid, extraUpMids, sortOverride, anchorRpid);
  }

  static async fetchPrevSubComments(
    oid: string,
    type: number,
    rootRpid: string,
    fallbackUpMid: number = 0,
    extraUpMids?: number[],
    sortOverride?: number
  ): Promise<CommentItem[]> {
    return await BiliCommentApi.fetchPrevSubComments(oid, type, rootRpid, fallbackUpMid, extraUpMids, sortOverride);
  }

  static getLastSubCommentsHasMore(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    return BiliCommentApi.getLastSubCommentsHasMore(oid, type, rootRpid, sortOverride);
  }

  static getLastSubCommentsHasPrev(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    return BiliCommentApi.getLastSubCommentsHasPrev(oid, type, rootRpid, sortOverride);
  }

  static getLastSubCommentsOk(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    return BiliCommentApi.getLastSubCommentsOk(oid, type, rootRpid, sortOverride);
  }

  static async fetchSubCommentDialog(
    oid: string,
    type: number,
    rootRpid: string,
    dialogRpid: string,
    minFloor: number = 0,
    size: number = 20,
    fallbackUpMid: number = 0,
    extraUpMids?: number[],
    paginationOffset: string = ''
  ): Promise<CommentDialogPage> {
    return await BiliCommentApi.fetchSubCommentDialog(oid, type, rootRpid, dialogRpid, minFloor, size, fallbackUpMid, extraUpMids, paginationOffset);
  }

  static async likeComment(oid: string, type: number, rpid: string, like: boolean): Promise<boolean> {
    return await BiliCommentApi.likeComment(oid, type, rpid, like);
  }

  static currentUserMid(): number {
    return BiliCommentApi.currentUserMid();
  }

  static canDeleteComment(c: CommentItem, ownerMid: number = 0): boolean {
    return BiliCommentApi.canDeleteComment(c, ownerMid);
  }

  static async deleteComment(oid: string, type: number, rpid: string): Promise<boolean> {
    return await BiliCommentApi.deleteComment(oid, type, rpid);
  }

  static async postComment(
    oid: string,
    type: number,
    message: string,
    root: string = '',
    parent: string = '',
    pictures?: UploadedDynPic[],
    atNameToMid?: Record<string, number>
  ): Promise<boolean> {
    return await BiliCommentApi.postComment(oid, type, message, root, parent, pictures, atNameToMid);
  }

  static async searchMentionUsers(keyword: string): Promise<CommentMentionUser[]> {
    return await BiliCommentApi.searchMentionUsers(keyword);
  }

  static rememberMentionMid(rawUname: string, mid: number): void {
    BiliCommentApi.rememberMentionMid(rawUname, mid);
  }

  static lookupCachedMentionMid(rawUname: string): number {
    return BiliCommentApi.lookupCachedMentionMid(rawUname);
  }

  static async dislikeComment(oid: string, type: number, rpid: string, dislike: boolean): Promise<boolean> {
    return await BiliCommentApi.dislikeComment(oid, type, rpid, dislike);
  }

  // ===================== Domain Delegates: Bangumi =====================

  static async fetchBangumiDetail(seasonId: number, epId: number = 0): Promise<VideoDetailModel | null> {
    return await BiliBangumiApi.fetchBangumiDetail(seasonId, epId);
  }

  static async fetchBangumiUserStatus(seasonId: number): Promise<BangumiUserStatus> {
    return await BiliBangumiApi.fetchBangumiUserStatus(seasonId);
  }

  static async fetchBangumiPlayUrl(epId: number, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    return await BiliBangumiApi.fetchBangumiPlayUrl(epId, cid, qn);
  }

  static async followBangumi(seasonId: number, follow: boolean): Promise<boolean> {
    return await BiliBangumiApi.followBangumi(seasonId, follow);
  }
}
