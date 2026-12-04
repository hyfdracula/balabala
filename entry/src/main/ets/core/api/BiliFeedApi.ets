import { Format } from '../../common/Format';
import { BangumiCardItem, SearchUpItem, VideoCardItem } from '../../common/Types';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { avToBv, md5Hex } from '../net/Md5';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';

const LIVE_APP_KEY: string = '1d8b6e7d45233436';
const LIVE_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';
const LIVE_APP_UA: string = 'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com)';

function signLiveAppParams(params: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = LIVE_APP_KEY;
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
  out['sign'] = md5Hex(parts.join('&') + LIVE_APP_SEC);
  return out;
}

export interface SearchResultBundle {
  videos: VideoCardItem[];
  ups: SearchUpItem[];
  bangumis: BangumiCardItem[];
  lives: VideoCardItem[];
  error: string;
}

export interface FeedResult {
  items: VideoCardItem[];
  error: string;
}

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

function parseStandardVideo(raw: Record<string, Object>, idxPrefix: string, idx: number): VideoCardItem | null {
  const bvid: string = asStr(raw['bvid']);
  const aid: number = asNum(raw['aid'] ?? raw['id']);
  if (bvid === '' && aid <= 0) {
    return null;
  }
  const owner: Record<string, Object> | null = asObj(raw['owner']);
  const stat: Record<string, Object> | null = asObj(raw['stat']);
  const rcmdReason: Record<string, Object> | null = asObj(raw['rcmd_reason']);
  const dim: Record<string, Object> | null = asObj(raw['dimension']);
  let dimW: number | undefined = undefined;
  let dimH: number | undefined = undefined;
  if (dim !== null) {
    const rw: number = asNum(dim['width']);
    const rh: number = asNum(dim['height']);
    const rot: number = asNum(dim['rotate']);
    if (rw > 0 && rh > 0) {
      dimW = rot === 1 ? rh : rw;
      dimH = rot === 1 ? rw : rh;
    }
  }
  if (dimW === undefined && asStr(raw['goto']) === 'vertical_av') {
    dimW = 720;
    dimH = 1280;
  }
  const badge: string = rcmdReason !== null ? asStr(rcmdReason['content']) : '';
  const isCharge: boolean = raw['is_upower_exclusive'] === true ||
    badge.indexOf('充电专属') >= 0 ||
    asStr(raw['rights']).indexOf('upower') >= 0;
  const item: VideoCardItem = {
    id: idxPrefix + '_' + (bvid !== '' ? bvid : String(aid)) + '_' + idx,
    bvid: bvid,
    aid: aid,
    cid: asNum(raw['cid']),
    title: Format.stripHtml(asStr(raw['title'])),
    cover: Format.imgUrl(asStr(raw['pic']), 480),
    ownerName: owner !== null ? asStr(owner['name']) : asStr(raw['author']),
    ownerMid: owner !== null ? asNum(owner['mid']) : asNum(raw['mid']),
    ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 100) : '',
    viewCount: stat !== null ? asNum(stat['view']) : asNum(raw['play']),
    danmakuCount: stat !== null ? asNum(stat['danmaku']) : asNum(raw['video_review']),
    likeCount: stat !== null ? asNum(stat['like']) : asNum(raw['like']),
    duration: typeof raw['duration'] === 'string'
      ? parseDurationText(raw['duration'] as string)
      : asNum(raw['duration']),
    pubdate: asNum(raw['pubdate'] ?? raw['senddate']),
    tname: asStr(raw['tname']),
    badgeText: badge,
    isLive: false,
    roomId: 0,
    progressSec: 0,
    width: dimW,
    height: dimH,
    isChargeOnly: isCharge
  };
  return item;
}

/**
 * 首页四大内容流（推荐 / 热门[含每周必看与入站必刷] / 排行榜 / 直播）与搜索 API。
 */
export class BiliFeedApi {
  /** 尝试拉取 B 站 App 端推荐流（/x/v2/feed/index），失败自动平滑回退 Web 推荐 */
  private static async fetchAppRecommendRaw(freshIdx: number, guestOnly: boolean = false): Promise<VideoCardItem[]> {
    const extra: Record<string, string> | undefined = guestOnly ? { '__guest__': '1' } : undefined;
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/feed/index',
      {
        'build': '8430300',
        'c_locale': 'zh_CN',
        'channel': 'master',
        'column': '2',
        'device': 'phone',
        'idx': String(freshIdx),
        'mobi_app': 'android_i',
        'network': 'wifi',
        'platform': 'android',
        'pull': freshIdx <= 1 ? 'true' : 'false',
        'qn': '32',
        's_locale': 'zh_CN'
      },
      extra
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawList = data !== null ? data['items'] : undefined;
    if (!Array.isArray(rawList)) {
      return [];
    }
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
      const coverTxt: string = asStr(obj['cover_left_text_1']);
      const durTxt: string = asStr(obj['cover_right_text']);
      const rcmd: Record<string, Object> | null = asObj(obj['rcmd_reason_style']);
      const badgeStyle: Record<string, Object> | null = asObj(obj['badge_style']);
      const badgeTxt: string = rcmd !== null ? asStr(rcmd['text']) : '';
      const styleBadge: string = badgeStyle !== null ? asStr(badgeStyle['text']) : '';
      const isChargeApp: boolean = badgeTxt.indexOf('充电专属') >= 0 || styleBadge.indexOf('充电专属') >= 0;
      const appDim: Record<string, Object> | null = asObj(obj['dimension']) ?? (playerArgs !== null ? asObj(playerArgs['dimension']) : null);
      let appW: number | undefined = cardGoto === 'vertical_av' ? 720 : undefined;
      let appH: number | undefined = cardGoto === 'vertical_av' ? 1280 : undefined;
      if (appDim !== null) {
        const aw: number = asNum(appDim['width']);
        const ah: number = asNum(appDim['height']);
        const rot: number = asNum(appDim['rotate']);
        if (aw > 0 && ah > 0) {
          appW = rot === 1 ? ah : aw;
          appH = rot === 1 ? aw : ah;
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
              appW = urot === 1 ? uh : uw;
              appH = urot === 1 ? uw : uh;
            }
          }
        }
      }
      out.push({
        id: 'app_' + aid + '_' + freshIdx + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: cid,
        title: Format.stripHtml(asStr(obj['title'])),
        cover: Format.imgUrl(asStr(obj['cover']), 640),
        ownerName: args !== null ? asStr(args['up_name']) : asStr(obj['desc']),
        ownerMid: args !== null ? asNum(args['up_id']) : 0,
        ownerFace: '',
        viewCount: coverTxt.indexOf('万') >= 0
          ? Math.round(Number(coverTxt.replace('万', '')) * 10000)
          : asNum(coverTxt),
        danmakuCount: 0,
        likeCount: 0,
        duration: parseDurationText(durTxt),
        pubdate: 0,
        tname: args !== null ? asStr(args['tname']) : '',
        badgeText: badgeTxt !== '' ? badgeTxt : styleBadge,
        isLive: false,
        roomId: 0,
        progressSec: 0,
        width: appW,
        height: appH,
        isChargeOnly: isChargeApp
      });
    }
    return out;
  }

  private static async fetchWebRecommendRaw(freshIdx: number, ps: number, guestOnly: boolean): Promise<FeedResult> {
    const extra: Record<string, string> | undefined = guestOnly ? { '__guest__': '1' } : undefined;
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/index/top/feed/rcmd',
      {
        'version': '1',
        'feed_version': 'V8',
        'homepage_ver': '1',
        'ps': String(ps),
        'fresh_idx': String(freshIdx),
        'brush': String(freshIdx),
        'fresh_type': '4'
      },
      extra
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载推荐失败' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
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
    return { items: out, error: '' };
  }

  static async fetchRecommend(freshIdx: number, ps: number = 16): Promise<FeedResult> {
    const cfg: AppSettings = PrefsStore.settings();
    const guestOnly: boolean = cfg.guestRcmdMode;
    const mode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
    let rawItems: VideoCardItem[] = [];
    let webErr: string = '';

    if (mode === 'merge') {
      // PiliNara App + Web 混合推荐流：并发拉取并按 BV 去重交错呈现
      const pair = await Promise.all([
        BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly),
        BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly)
      ]);
      const appList: VideoCardItem[] = pair[0];
      const webList: VideoCardItem[] = pair[1].items;
      webErr = pair[1].error;
      const seenBv: Set<string> = new Set<string>();
      const maxLen: number = Math.max(appList.length, webList.length);
      for (let i = 0; i < maxLen; i++) {
        if (i < webList.length) {
          const w: VideoCardItem = webList[i];
          const wk: string = w.bvid !== '' ? w.bvid : String(w.aid);
          if (!seenBv.has(wk)) {
            seenBv.add(wk);
            rawItems.push(w);
          }
        }
        if (i < appList.length) {
          const a: VideoCardItem = appList[i];
          const ak: string = a.bvid !== '' ? a.bvid : String(a.aid);
          if (!seenBv.has(ak)) {
            seenBv.add(ak);
            rawItems.push(a);
          }
        }
      }
    } else if (mode === 'app') {
      rawItems = await BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly);
      if (rawItems.length === 0) {
        const fallbackRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly);
        rawItems = fallbackRes.items;
        webErr = fallbackRes.error;
      }
    } else {
      const webRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(freshIdx, ps, guestOnly);
      rawItems = webRes.items;
      webErr = webRes.error;
    }

    if (rawItems.length === 0 && webErr !== '') {
      return { items: [], error: webErr };
    }

    // 应用全局统一内容屏蔽与筛选引擎（含白名单、正则、充电专属、已关注豁免）
    let filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(rawItems, 'rcmd');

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

    return { items: filtered, error: '' };
  }

  private static storyFreshIdx: number = 0;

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

  /** 拉取竖屏 Story 推荐流：登录态优先走带 WBI+Cookie 的个性化 Web 推荐源（并按需融合锚点相关视频），游客/兜底走原生 Story 流 */
  static async fetchStoryFeed(anchorAid: number = 0, anchorBvid: string = '', blendRelated: boolean = false): Promise<FeedResult> {
    const cfg: AppSettings = PrefsStore.settings();
    BiliFeedApi.storyFreshIdx = (BiliFeedApi.storyFreshIdx % 99) + 1;
    const freshIdx: number = BiliFeedApi.storyFreshIdx;

    // 1. 已登录且非游客推荐模式：app.bilibili.com Story 接口不认 Web SESSDATA，会退化为全站热门；
    //    改为拉取带完整登录态 + WBI 签名的个性化推荐流（首页同源），确保竖屏连刷与个人兴趣一致。
    if (BiliHttp.hasLoginCookie() && !cfg.guestRcmdMode) {
      const webRes: FeedResult = await BiliFeedApi.fetchWebRecommendRaw(freshIdx, 16, false);
      let combined: VideoCardItem[] = webRes.items;
      // 若从指定视频进入竖屏连刷，首屏适量混排同视频相关推荐，兼顾上下文连续性与个性化兴趣
      if (blendRelated && (anchorBvid !== '' || anchorAid > 0)) {
        const relParams: Record<string, string> = anchorBvid !== ''
          ? { 'bvid': anchorBvid }
          : { 'aid': String(anchorAid) };
        const relRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/archive/related', relParams);
        if (relRes.ok && relRes.raw !== null) {
          const rawRel = relRes.raw['data'];
          const relItems: VideoCardItem[] = [];
          if (Array.isArray(rawRel)) {
            for (let i = 0; i < rawRel.length && relItems.length < 4; i++) {
              const obj: Record<string, Object> | null = asObj(rawRel[i] as Object);
              if (obj === null) {
                continue;
              }
              const parsed: VideoCardItem | null = parseStandardVideo(obj, 'story_rel_' + freshIdx, i);
              if (parsed !== null) {
                relItems.push(parsed);
              }
            }
          }
          if (relItems.length > 0) {
            const merged: VideoCardItem[] = [];
            const seen: Set<string> = new Set<string>();
            const maxLen: number = Math.max(combined.length, relItems.length);
            for (let i = 0; i < maxLen; i++) {
              if (i < combined.length) {
                const wk: string = combined[i].bvid !== '' ? combined[i].bvid : String(combined[i].aid);
                if (!seen.has(wk)) {
                  seen.add(wk);
                  merged.push(combined[i]);
                }
              }
              if (i < relItems.length) {
                const rk: string = relItems[i].bvid !== '' ? relItems[i].bvid : String(relItems[i].aid);
                if (!seen.has(rk)) {
                  seen.add(rk);
                  merged.push(relItems[i]);
                }
              }
            }
            combined = merged;
          }
        }
      }
      const filteredPersonal: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(combined, cfg);
      if (filteredPersonal.length > 0) {
        return { items: filteredPersonal, error: '' };
      }
    }

    // 2. 游客模式或个性化推荐暂时为空时，拉取原生 Story 流并同样接入屏蔽与过滤引擎
    await BiliHttp.ensureBuvid();
    const params: Record<string, string> = {
      'build': '8430300',
      'mobi_app': 'android',
      'platform': 'android',
      'ps': '10',
      'vm': '1',
      'display_id': String(freshIdx),
      'pull': freshIdx <= 1 ? 'true' : 'false'
    };
    if (anchorAid > 0) {
      params['aid'] = String(anchorAid);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/feed/index/story',
      params,
      { 'user-agent': 'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com)' }
    );
    const out: VideoCardItem[] = [];
    if (res.ok && res.raw !== null) {
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['items'] : undefined;
      if (Array.isArray(list)) {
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
          const dim: Record<string, Object> | null = asObj(obj['dimension']);
          const rawBv: string = asStr(obj['bvid']) !== ''
            ? asStr(obj['bvid'])
            : (playerArgs !== null ? asStr(playerArgs['bvid']) : '');
          const aid: number = playerArgs !== null ? asNum(playerArgs['aid']) : asNum(obj['param']);
          const cid: number = playerArgs !== null ? asNum(playerArgs['cid']) : 0;
          const bvid: string = rawBv !== '' ? rawBv : (aid > 0 ? avToBv(aid) : '');
          if (bvid === '' && aid <= 0) {
            continue;
          }
          let dimW: number = dim !== null ? asNum(dim['width']) : 1080;
          let dimH: number = dim !== null ? asNum(dim['height']) : 1920;
          const rot: number = dim !== null ? asNum(dim['rotate']) : 0;
          if ((rot === 90 || rot === 270) && dimW > 0 && dimH > 0) {
            const tmp: number = dimW;
            dimW = dimH;
            dimH = tmp;
          }
          out.push({
            id: 'story_' + (bvid !== '' ? bvid : String(aid)) + '_' + Date.now() + '_' + i,
            bvid: bvid,
            aid: aid,
            cid: cid,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(asStr(obj['cover']), 720),
            ownerName: owner !== null ? asStr(owner['name']) : '',
            ownerMid: owner !== null ? asNum(owner['mid']) : 0,
            ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 120) : '',
            viewCount: stat !== null ? asNum(stat['view']) : 0,
            danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
            likeCount: stat !== null ? asNum(stat['like']) : 0,
            duration: asNum(obj['duration']),
            pubdate: asNum(obj['pubdate']),
            tname: '竖屏',
            badgeText: 'Story',
            isLive: false,
            roomId: 0,
            progressSec: 0,
            width: dimW,
            height: dimH
          });
        }
      }
    }
    const filteredStory: VideoCardItem[] = BiliFeedApi.applyRecommendPostFilters(out, cfg);
    if (filteredStory.length > 0) {
      return { items: filteredStory, error: '' };
    }
    // 兜底：若 Story 接口暂时限流或空列表，自动平滑降级到推荐流确保永不白屏
    return await BiliFeedApi.fetchRecommend(freshIdx, 12);
  }

  /** 拉取搜索「发现」推荐词 */
  static async fetchSearchDiscover(): Promise<string[]> {
    const out: string[] = [];
    const defRes: HttpJsonResult = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/default', {});
    if (defRes.ok && defRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(defRes.raw['data']);
      const show: string = d !== null ? asStr(d['show_name']) : '';
      if (show !== '') {
        out.push(show);
      }
    }
    const presets: string[] = ['鸿蒙 HarmonyOS', '科技数码评测', '影视飓风', '罗翔说刑法', '原神', '4K HDR 演示', '独立游戏', '纪录片'];
    for (let i = 0; i < presets.length && out.length < 8; i++) {
      if (out.indexOf(presets[i]) < 0) {
        out.push(presets[i]);
      }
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
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '' };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'hot_' + page, i);
      if (item !== null) {
        out.push(item);
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'hot'), error: '' };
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
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'weekly', i);
      if (item !== null) {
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
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'precious', i);
      if (item !== null) {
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
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'rank_' + rid, i);
      if (item !== null) {
        item.badgeText = 'TOP ' + (i + 1);
        out.push(item);
      }
    }
    return { items: HomeFilterEngine.filterVideosForScope(out, 'rank'), error: '' };
  }

  static async fetchLiveList(page: number = 1, pageSize: number = 24): Promise<FeedResult> {
    return await BiliFeedApi.fetchLiveByArea(0, page, pageSize);
  }

  static async fetchHotSearch(): Promise<string[]> {
    const out: string[] = [];
    const wbiRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/square',
      { 'limit': '14' }
    );
    if (wbiRes.ok && wbiRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(wbiRes.raw['data']);
      const trending: Record<string, Object> | null = data !== null ? asObj(data['trending']) : null;
      const list = trending !== null ? trending['list'] : undefined;
      if (Array.isArray(list)) {
        for (let i = 0; i < list.length && out.length < 16; i++) {
          const obj: Record<string, Object> | null = asObj(list[i] as Object);
          if (obj !== null) {
            const kw: string = asStr(obj['show_name'] ?? obj['keyword']);
            if (kw !== '') {
              out.push(kw);
            }
          }
        }
      }
    }
    if (out.length > 0) {
      return out;
    }
    const res: HttpJsonResult = await BiliHttp.getJson('https://s.search.bilibili.com/main/hotword');
    if (res.raw === null) {
      return [];
    }
    const list = res.raw['list'];
    if (!Array.isArray(list)) {
      return [];
    }
    for (let i = 0; i < list.length && out.length < 16; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj !== null) {
        const kw: string = asStr(obj['show_name'] ?? obj['keyword']);
        if (kw !== '') {
          out.push(kw);
        }
      }
    }
    return out;
  }

  /** 直播分区筛选列表（使用无 -352 风控的签名 App 接口 /room/v3/Area/getRoomList） */
  static async fetchLiveByArea(parentAreaId: number, page: number = 1, pageSize: number = 24): Promise<FeedResult> {
    const areaId: number = parentAreaId > 0 ? parentAreaId : 0;
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/room/v3/Area/getRoomList',
      signLiveAppParams({
        'parent_area_id': String(areaId),
        'area_id': '0',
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
    const rawList = data !== null ? data['list'] : undefined;
    if (!Array.isArray(rawList)) {
      return { items: [], error: '' };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < rawList.length && out.length < pageSize; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const roomId: number = asNum(obj['roomid']);
      if (roomId <= 0) {
        continue;
      }
      const watched: Record<string, Object> | null = asObj(obj['watched_show']);
      const rawCover: string = asStr(obj['cover'] ?? obj['user_cover'] ?? obj['system_cover']);
      out.push({
        id: 'live_a_' + areaId + '_' + roomId + '_' + page,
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
    return { items: out, error: '' };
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
      return { items: out, error: '' };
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
    return { items: out, error: '' };
  }

  /** 拉取番剧 / 国创 / 纪录片 / 电影 / 电视剧 PGC 索引列表（对齐 PiliPlus 番剧频道） */
  static async fetchBangumiIndex(seasonType: number = 1, page: number = 1, pageSize: number = 21): Promise<BangumiCardItem[]> {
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
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return [];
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
        seasonTypeName: seasonType === 1 ? '番剧' : (seasonType === 4 ? '国创' : (seasonType === 3 ? '纪录片' : (seasonType === 2 ? '电影' : '电视剧')))
      });
    }
    return out;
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

  static async searchAll(
    keyword: string,
    page: number = 1,
    order: string = 'totalrank',
    duration: number = 0
  ): Promise<SearchResultBundle> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return { videos: [], ups: [], bangumis: [], lives: [], error: '' };
    }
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
      vParams
    );
    const videos: VideoCardItem[] = [];
    if (vRes.ok && vRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(vRes.raw['data']);
      const list = data !== null ? data['result'] : undefined;
      if (Array.isArray(list)) {
        for (let i = 0; i < list.length; i++) {
          const obj: Record<string, Object> | null = asObj(list[i] as Object);
          if (obj === null) {
            continue;
          }
          const item: VideoCardItem | null = parseStandardVideo(obj, 'sv_' + page + '_' + order, i);
          if (item !== null) {
            videos.push(item);
          }
        }
      }
    }

    const ups: SearchUpItem[] = [];
    const bangumis: BangumiCardItem[] = [];
    const lives: VideoCardItem[] = [];
    if (page === 1) {
      const extraRes = await Promise.all([
        BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
          'search_type': 'bili_user', 'keyword': kw, 'page': '1', 'page_size': '10'
        }),
        BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
          'search_type': 'media_bangumi', 'keyword': kw, 'page': '1', 'page_size': '12'
        }),
        BiliHttp.getWbiJson(BILI_API_BASE + '/x/web-interface/wbi/search/type', {
          'search_type': 'live_room', 'keyword': kw, 'page': '1', 'page_size': '12'
        })
      ]);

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
            const mid: number = asNum(uObj['mid']);
            if (mid <= 0) {
              continue;
            }
            ups.push({
              mid: mid,
              uname: Format.stripHtml(asStr(uObj['uname'])),
              face: Format.imgUrl(asStr(uObj['upic']), 120),
              sign: asStr(uObj['usign']),
              fans: asNum(uObj['fans']),
              videos: asNum(uObj['videos'])
            });
          }
        }
      }

      const bRes: HttpJsonResult = extraRes[1];
      if (bRes.ok && bRes.raw !== null) {
        const bData: Record<string, Object> | null = asObj(bRes.raw['data']);
        const bList = bData !== null ? bData['result'] : undefined;
        if (Array.isArray(bList)) {
          for (let i = 0; i < bList.length; i++) {
            const bo: Record<string, Object> | null = asObj(bList[i] as Object);
            if (bo === null) {
              continue;
            }
            const sid: number = asNum(bo['season_id']);
            if (sid <= 0) {
              continue;
            }
            const mediaScore: Record<string, Object> | null = asObj(bo['media_score']);
            bangumis.push({
              seasonId: sid,
              epId: 0,
              title: Format.stripHtml(asStr(bo['title'])),
              cover: Format.imgUrl(asStr(bo['cover']), 480),
              badge: asStr(bo['season_type_name']),
              indexShow: asStr(bo['index_show']),
              score: mediaScore !== null && asNum(mediaScore['score']) > 0 ? String(asNum(mediaScore['score'])) : '',
              desc: Format.stripHtml(asStr(bo['desc'])),
              seasonTypeName: asStr(bo['season_type_name'])
            });
          }
        }
      }

      const lRes: HttpJsonResult = extraRes[2];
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
    }

    const filteredSearchVideos: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(videos, 'search');
    return {
      videos: filteredSearchVideos,
      ups: ups,
      bangumis: bangumis,
      lives: lives,
      error: !vRes.ok && videos.length === 0 ? (vRes.message !== '' ? vRes.message : '搜索失败') : ''
    };
  }
}
