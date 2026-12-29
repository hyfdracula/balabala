import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  PlayStreamBundle,
  VideoDetailModel,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoStreamTrack
} from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';
import { PrefsStore } from '../storage/PrefsStore';
import {
  asNum,
  asObj,
  asStr,
  parseDashTrack,
  parseSupportFormatCodecs,
  qualityLabelOf
} from './BiliApiJson';
import {
  hasPlayableStreamBundleMedia,
  PlayUrlFailureSignal,
  resolvePlayUrlRetryDelayMs,
  shouldFallbackToSimplifiedClassicDash,
  shouldRetryPlayUrlOnWbi
} from './PlayUrlResilienceRules';

export interface BangumiUserStatus {
  ok: boolean;
  followed: boolean;
  login: boolean;
  followStatus: number;
}

const PURE_BANGUMI_EP_NUM_RE: RegExp = /^\d+(?:\.\d+)?$/;

/** 判断 PGC 分集短标题是否为纯数字编号（如 "1" / "001" / "12.5"） */
export function isPureBangumiEpisodeNumber(raw: string): boolean {
  const clean: string = raw.trim();
  return clean !== '' && PURE_BANGUMI_EP_NUM_RE.test(clean);
}

/** 按 PGC season_type 推导纯数字分集量词（番剧/国创用「话」，综艺用「期」，其余影视剧/纪录片用「集」） */
export function resolveBangumiEpisodeUnit(seasonTypeNum: number): string {
  if (seasonTypeNum === 1 || seasonTypeNum === 4) {
    return '话';
  }
  if (seasonTypeNum === 7) {
    return '期';
  }
  return '集';
}

/** 按 PGC 分类中文标签（detail.tname）推导总集数量词（供播放页副标题等下游视图统一复用） */
export function resolveBangumiUnitByTypeLabel(seasonTypeLabel: string): string {
  const clean: string = seasonTypeLabel.trim();
  if (clean === '番剧' || clean === '国创') {
    return '话';
  }
  if (clean === '综艺') {
    return '期';
  }
  return '集';
}

/**
 * 格式化 PGC（番剧/国创/综艺/影视/纪录片）单集展示标题：
 * - 优先使用 B 站服务端已按内容类型排好的权威 `show_title`，杜绝对非数字标题盲拼「第...话」；
 * - 若 `show_title` 为纯数字编号且允许补量词（如部分无副标题电视剧/国创仅返回 "1"/"001"），按类型补全为「第1集」/「第001话」；
 * - 若 `show_title` 缺失，则仅在 `title` 为纯数字编号时补量词，否则直接保留原短标题并按需拼接 `long_title`；
 * - 全部字段均为空时回退至 `fallbackLabel`。
 */
export function formatBangumiEpisodeTitle(
  showTitleRaw: string,
  titleRaw: string,
  longTitleRaw: string,
  seasonTypeNum: number = 0,
  wrapPureNumeric: boolean = true,
  fallbackLabel: string = ''
): string {
  const showTitle: string = showTitleRaw.trim().replace(/\s+/g, ' ');
  const titlePart: string = titleRaw.trim().replace(/\s+/g, ' ');
  const longTitle: string = longTitleRaw.trim().replace(/\s+/g, ' ');
  const unit: string = resolveBangumiEpisodeUnit(seasonTypeNum);

  if (showTitle !== '') {
    if (wrapPureNumeric && isPureBangumiEpisodeNumber(showTitle)) {
      const numbered: string = '第' + showTitle + unit;
      return longTitle !== '' ? (numbered + ' ' + longTitle) : numbered;
    }
    return showTitle;
  }

  if (titlePart !== '') {
    const head: string = (wrapPureNumeric && isPureBangumiEpisodeNumber(titlePart))
      ? ('第' + titlePart + unit)
      : titlePart;
    if (longTitle !== '' && longTitle !== head && longTitle !== titlePart) {
      return head + ' ' + longTitle;
    }
    return head;
  }

  if (longTitle !== '') {
    return longTitle;
  }
  return fallbackLabel.trim().replace(/\s+/g, ' ');
}

/** 拼接 PGC 播放页主标题（季标题 + 当前分集标题，避免空分集尾空格或重复季标题前缀） */
export function formatBangumiDetailTitle(seasonTitle: string, epTitle: string): string {
  const s: string = seasonTitle.trim().replace(/\s+/g, ' ');
  const e: string = epTitle.trim().replace(/\s+/g, ' ');
  if (s === '') {
    return e;
  }
  if (e === '') {
    return s;
  }
  if (e === s || e.indexOf(s + ' ') === 0 || e.indexOf(s + '\uFF1A') === 0 || e.indexOf(s + ':') === 0) {
    return e;
  }
  return s + ' ' + e;
}

export class BiliBangumiApi {
  /** 拉取番剧 / 影视 PGC 剧集详情与全部正片分集 */
  static async fetchBangumiDetail(seasonId: number, epId: number = 0): Promise<VideoDetailModel | null> {
    const params: Record<string, string> = {};
    if (epId > 0) {
      params['ep_id'] = String(epId);
    } else if (seasonId > 0) {
      params['season_id'] = String(seasonId);
    } else {
      return null;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/view/web/season', params);
    if (!res.ok || res.raw === null) {
      return null;
    }
    const r: Record<string, Object> | null = asObj(res.raw['result']);
    if (r === null) {
      return null;
    }
    const stat: Record<string, Object> | null = asObj(r['stat']);
    const seasonTypeNum: number = asNum(r['type'] ?? r['season_type'] ?? r['show_season_type'], 0);
    const eps: VideoSeasonEpisode[] = [];
    const pages: VideoPagePart[] = [];
    const rawEps = r['episodes'];
    let curEp: VideoSeasonEpisode | null = null;
    let matchedMainEp: boolean = false;
    const seenEpIds: Set<number> = new Set<number>();
    if (Array.isArray(rawEps)) {
      for (let i = 0; i < rawEps.length; i++) {
        const eo: Record<string, Object> | null = asObj(rawEps[i] as Object);
        if (eo === null) {
          continue;
        }
        const eid: number = asNum(eo['id']);
        const showTitle: string = asStr(eo['show_title']);
        const titlePart: string = asStr(eo['title']);
        const longTitle: string = asStr(eo['long_title']);
        const label: string = formatBangumiEpisodeTitle(
          showTitle,
          titlePart,
          longTitle,
          seasonTypeNum,
          true,
          '第' + String(i + 1) + resolveBangumiEpisodeUnit(seasonTypeNum)
        );
        const rawBgmCover: string = asStr(eo['cover']) !== '' ? asStr(eo['cover']) : asStr(r['cover']);
        const epObj: VideoSeasonEpisode = {
          bvid: asStr(eo['bvid']),
          aid: asNum(eo['aid']),
          cid: asNum(eo['cid']),
          title: label,
          cover: Format.imgUrl(rawBgmCover, 480),
          duration: Math.floor(asNum(eo['duration']) / 1000),
          epId: eid,
          badge: asStr(eo['badge'])
        };
        eps.push(epObj);
        if (eid > 0) {
          seenEpIds.add(eid);
        }
        pages.push({
          cid: epObj.cid,
          page: eps.length,
          part: label,
          duration: epObj.duration
        });
        if (epId > 0 && eid === epId) {
          curEp = epObj;
          matchedMainEp = true;
        } else if (curEp === null && i === 0) {
          curEp = epObj;
        }
      }
    }
    // 兼容预告/花絮/PV 等位于 result.section 下的剧集（例如追剧更新动态指向第一集预告，或新剧尚未上线正片仅有预告）
    if (!matchedMainEp && (epId > 0 || eps.length === 0)) {
      const rawSections = r['section'];
      if (Array.isArray(rawSections)) {
        let matchedSecEps: VideoSeasonEpisode[] = [];
        let matchedSecTarget: VideoSeasonEpisode | null = null;
        const allSecEps: VideoSeasonEpisode[] = [];
        for (let si = 0; si < rawSections.length; si++) {
          const secObj: Record<string, Object> | null = asObj(rawSections[si] as Object);
          if (secObj === null) {
            continue;
          }
          const secTitle: string = asStr(secObj['title']);
          const secRawEps = secObj['episodes'];
          if (!Array.isArray(secRawEps)) {
            continue;
          }
          const curSecList: VideoSeasonEpisode[] = [];
          let hitInThisSec: boolean = false;
          for (let ei = 0; ei < secRawEps.length; ei++) {
            const seo: Record<string, Object> | null = asObj(secRawEps[ei] as Object);
            if (seo === null) {
              continue;
            }
            const seid: number = asNum(seo['id']);
            const showTitle: string = asStr(seo['show_title']);
            const sTitlePart: string = asStr(seo['title']);
            const sLongTitle: string = asStr(seo['long_title']);
            const sLabel: string = formatBangumiEpisodeTitle(
              showTitle,
              sTitlePart,
              sLongTitle,
              seasonTypeNum,
              false,
              secTitle !== '' ? secTitle : '预告'
            );
            const rawSecCover: string = asStr(seo['cover']) !== '' ? asStr(seo['cover']) : asStr(r['cover']);
            const rawBadge: string = asStr(seo['badge']).trim();
            const secEp: VideoSeasonEpisode = {
              bvid: asStr(seo['bvid']),
              aid: asNum(seo['aid']),
              cid: asNum(seo['cid']),
              title: sLabel,
              cover: Format.imgUrl(rawSecCover, 480),
              duration: Math.floor(asNum(seo['duration']) / 1000),
              epId: seid,
              badge: rawBadge !== '' ? rawBadge : (secTitle !== '' ? secTitle : '预告')
            };
            curSecList.push(secEp);
            allSecEps.push(secEp);
            if (epId > 0 && seid === epId && matchedSecTarget === null) {
              matchedSecTarget = secEp;
              hitInThisSec = true;
            }
          }
          if (hitInThisSec) {
            matchedSecEps = curSecList;
          }
        }
        const toAppend: VideoSeasonEpisode[] = matchedSecTarget !== null
          ? matchedSecEps
          : (eps.length === 0 ? allSecEps : []);
        for (let ai = 0; ai < toAppend.length; ai++) {
          const item: VideoSeasonEpisode = toAppend[ai];
          const itemEid: number = item.epId ?? 0;
          if (itemEid > 0 && seenEpIds.has(itemEid)) {
            continue;
          }
          if (itemEid > 0) {
            seenEpIds.add(itemEid);
          }
          eps.push(item);
          pages.push({
            cid: item.cid,
            page: eps.length,
            part: item.title,
            duration: item.duration
          });
        }
        if (matchedSecTarget !== null) {
          curEp = matchedSecTarget;
        } else if (curEp === null && eps.length > 0) {
          curEp = eps[0];
        }
      }
    }
    const sid: number = asNum(r['season_id'], seasonId);
    const sTitle: string = asStr(r['season_title'] ?? r['title']);
    let seasonTypeLabel: string = '影视';
    if (seasonTypeNum === 1) {
      seasonTypeLabel = '番剧';
    } else if (seasonTypeNum === 4) {
      seasonTypeLabel = '国创';
    } else if (seasonTypeNum === 2) {
      seasonTypeLabel = '电影';
    } else if (seasonTypeNum === 3) {
      seasonTypeLabel = '纪录片';
    } else if (seasonTypeNum === 5) {
      seasonTypeLabel = '电视剧';
    } else if (seasonTypeNum === 7) {
      seasonTypeLabel = '综艺';
    }
    const userStatus: Record<string, Object> | null = asObj(r['user_status']);
    let bgmFollowed: boolean | undefined = undefined;
    if (userStatus !== null) {
      const usFollow: number = asNum(userStatus['follow'], -1);
      const usLogin: number = asNum(userStatus['login'], 0);
      if (usFollow === 1) {
        bgmFollowed = true;
      } else if (usFollow === 0 && usLogin === 1) {
        bgmFollowed = false;
      }
    }
    return {
      bvid: curEp !== null ? curEp.bvid : '',
      aid: curEp !== null ? curEp.aid : 0,
      cid: curEp !== null ? curEp.cid : 0,
      title: curEp !== null ? formatBangumiDetailTitle(sTitle, curEp.title) : sTitle,
      desc: asStr(r['evaluate']),
      cover: Format.imgUrl(asStr(r['cover']), 960),
      duration: curEp !== null ? curEp.duration : 0,
      pubdate: 0,
      tname: seasonTypeLabel,
      ownerMid: 0,
      ownerName: sTitle,
      ownerFace: Format.imgUrl(asStr(r['cover']), 120),
      viewCount: stat !== null ? asNum(stat['views']) : 0,
      danmakuCount: stat !== null ? asNum(stat['danmakus']) : 0,
      replyCount: stat !== null ? asNum(stat['reply']) : 0,
      favoriteCount: stat !== null ? asNum(stat['favorites']) : 0,
      coinCount: stat !== null ? asNum(stat['coins']) : 0,
      shareCount: stat !== null ? asNum(stat['share']) : 0,
      likeCount: stat !== null ? asNum(stat['likes']) : 0,
      pages: pages,
      seasonId: sid,
      seasonTitle: sTitle,
      seasonEpisodes: eps,
      isBangumi: true,
      epId: curEp !== null && curEp.epId !== undefined && curEp.epId > 0 ? curEp.epId : (epId > 0 ? epId : undefined),
      bangumiFollowed: bgmFollowed
    };
  }

  /** 查询当前登录账号对指定番剧 / 影视的实时追番状态（绕过 /season 匿名 CDN 缓存） */
  static async fetchBangumiUserStatus(seasonId: number): Promise<BangumiUserStatus> {
    const cleanSid: number = Math.floor(seasonId);
    if (!Number.isFinite(cleanSid) || cleanSid <= 0 || !BiliHttp.hasLoginCookie()) {
      return { ok: false, followed: false, login: false, followStatus: 0 };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/pgc/view/web/season/user/status',
      { 'season_id': String(cleanSid) }
    );
    if (!res.ok || res.raw === null) {
      return { ok: false, followed: false, login: false, followStatus: 0 };
    }
    const r: Record<string, Object> | null = asObj(res.raw['result']);
    if (r === null) {
      return { ok: false, followed: false, login: false, followStatus: 0 };
    }
    const followed: boolean = asNum(r['follow'], 0) === 1;
    const login: boolean = asNum(r['login'], 0) === 1;
    const followStatus: number = asNum(r['follow_status'], 0);
    return {
      ok: true,
      followed: followed,
      login: login,
      followStatus: followStatus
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

  private static parseBangumiPlayUrlBundle(d: Record<string, Object>, qn: number): PlayStreamBundle {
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
    const rawTimelength: number = asNum(d['timelength'], 0);
    const dashDurSec: number = dash !== null ? asNum(dash['duration'], 0) : 0;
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

  /** 拉取番剧 / 影视 PGC 播放流（DASH + 瞬时抖动退避重试 + 精简 DASH 降级 + 有效媒体轨强校验） */
  static async fetchBangumiPlayUrl(epId: number, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    if (epId <= 0 && cid <= 0) {
      return null;
    }
    const params: Record<string, string> = {
      'qn': String(qn),
      'fnval': '4048',
      'fnver': '0',
      'fourk': '1'
    };
    if (epId > 0) {
      params['ep_id'] = String(epId);
    }
    if (cid > 0) {
      params['cid'] = String(cid);
    }

    const extractPlayable = (res: HttpJsonResult): PlayStreamBundle | null => {
      if (!res.ok || res.raw === null) {
        return null;
      }
      const dObj: Record<string, Object> | null = asObj(res.raw['result']);
      if (dObj === null) {
        return null;
      }
      const parsed: PlayStreamBundle = BiliBangumiApi.parseBangumiPlayUrlBundle(dObj, qn);
      return hasPlayableStreamBundleMedia(parsed.dashVideos.length, parsed.dashAudios.length, parsed.durlFallbackUrl)
        ? parsed
        : null;
    };

    let lastRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/player/web/playurl', params);
    const primaryBundle: PlayStreamBundle | null = extractPlayable(lastRes);
    if (primaryBundle !== null) {
      return primaryBundle;
    }

    const netConnected: boolean = NetUtil.getCompactNetworkStatus().connected;
    const lastSignal: PlayUrlFailureSignal = {
      ok: lastRes.ok,
      statusCode: lastRes.statusCode,
      code: lastRes.code,
      hasData: false
    };

    // 命中瞬时限频 (-509/-799/429)、回源 5xx/-504 或连接重置 (statusCode=0) 时短退避重试一次（-10403 会员/地区终态 0ms 跳过）
    if (shouldRetryPlayUrlOnWbi(lastSignal, netConnected)) {
      await BiliBangumiApi.sleepMs(resolvePlayUrlRetryDelayMs(lastRes.code, lastRes.statusCode));
      const retryRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/player/web/playurl', params);
      lastRes = retryRes;
      const retryBundle: PlayStreamBundle | null = extractPlayable(retryRes);
      if (retryBundle !== null) {
        DiagLog.record('PLAYER', 'pgc_playurl_retry_ok ep=' + String(epId) + ' cid=' + String(cid));
        return retryBundle;
      }
    }

    // 针对高阶 qn (4K/HDR/杜比) 或 fnval=4048 偶发空流壳 / -400，降级标准 DASH (fnval=16, qn<=80) 再试一次
    if (shouldFallbackToSimplifiedClassicDash(qn, false, lastRes.code, lastRes.statusCode, netConnected)) {
      const simpleParams: Record<string, string> = {
        'qn': String(Math.min(Math.max(16, qn), 80)),
        'fnval': '16',
        'fnver': '0'
      };
      if (epId > 0) {
        simpleParams['ep_id'] = String(epId);
      }
      if (cid > 0) {
        simpleParams['cid'] = String(cid);
      }
      const simpleRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/player/web/playurl', simpleParams);
      lastRes = simpleRes;
      const simpleBundle: PlayStreamBundle | null = extractPlayable(simpleRes);
      if (simpleBundle !== null) {
        DiagLog.record('PLAYER', 'pgc_playurl_simple_dash_ok ep=' + String(epId) + ' cid=' + String(cid));
        return simpleBundle;
      }
    }

    DiagLog.record('PLAYER', 'pgc_playurl_miss ep=' + String(epId) + ' cid=' + String(cid) +
      ' http=' + String(lastRes.statusCode) + ' code=' + String(lastRes.code));
    return null;
  }

  /** 追番 / 取消追番 */
  static async followBangumi(seasonId: number, follow: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || seasonId <= 0) {
      return false;
    }
    const path: string = follow ? '/pgc/web/follow/add' : '/pgc/web/follow/del';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + path,
      { 'season_id': String(seasonId), 'csrf': csrf }
    );
    return res.ok;
  }
}
