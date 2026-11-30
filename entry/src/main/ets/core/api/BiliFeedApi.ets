import { Format } from '../../common/Format';
import { SearchUpItem, VideoCardItem } from '../../common/Types';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';

export interface SearchResultBundle {
  videos: VideoCardItem[];
  ups: SearchUpItem[];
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
  const badge: string = rcmdReason !== null ? asStr(rcmdReason['content']) : '';
  const item: VideoCardItem = {
    id: idxPrefix + '_' + (bvid !== '' ? bvid : String(aid)) + '_' + idx,
    bvid: bvid,
    aid: aid,
    cid: asNum(raw['cid']),
    title: Format.stripHtml(asStr(raw['title'])),
    cover: Format.imgUrl(asStr(raw['pic']), 640),
    ownerName: owner !== null ? asStr(owner['name']) : asStr(raw['author']),
    ownerMid: owner !== null ? asNum(owner['mid']) : asNum(raw['mid']),
    ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 100) : '',
    viewCount: stat !== null ? asNum(stat['view']) : asNum(raw['play']),
    danmakuCount: stat !== null ? asNum(stat['danmaku']) : asNum(raw['video_review']),
    likeCount: stat !== null ? asNum(stat['like']) : asNum(raw['like']),
    duration: typeof raw['duration'] === 'string'
      ? parseDurationText(raw['duration'] as string)
      : asNum(raw['duration']),
    pubdate: asNum(raw['pubdate']),
    tname: asStr(raw['tname']),
    badgeText: badge,
    isLive: false,
    roomId: 0,
    progressSec: 0
  };
  return item;
}

/**
 * 首页四大内容流（推荐 / 热门[含每周必看与入站必刷] / 排行榜 / 直播）与搜索 API。
 */
export class BiliFeedApi {
  /** 尝试拉取 B 站 App 端推荐流（/x/v2/feed/index），失败自动平滑回退 Web 推荐 */
  private static async fetchAppRecommendRaw(freshIdx: number): Promise<VideoCardItem[]> {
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
      }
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
      const coverTxt: string = asStr(obj['cover_left_text_1']);
      const durTxt: string = asStr(obj['cover_right_text']);
      const rcmd: Record<string, Object> | null = asObj(obj['rcmd_reason_style']);
      out.push({
        id: 'app_' + aid + '_' + freshIdx + '_' + i,
        bvid: '',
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
        badgeText: rcmd !== null ? asStr(rcmd['text']) : (cardGoto === 'vertical_av' ? '竖屏' : ''),
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
    }
    return out;
  }

  static async fetchRecommend(freshIdx: number, ps: number = 16): Promise<FeedResult> {
    const cfg: AppSettings = PrefsStore.settings();
    let rawItems: VideoCardItem[] = [];

    if (cfg.useAppRcmd) {
      rawItems = await BiliFeedApi.fetchAppRecommendRaw(freshIdx);
    }

    if (rawItems.length === 0) {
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
        }
      );
      if (!res.ok || res.raw === null) {
        return { items: [], error: res.message !== '' ? res.message : '加载推荐失败' };
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const rawList = data !== null ? data['item'] : undefined;
      if (Array.isArray(rawList)) {
        for (let i = 0; i < rawList.length; i++) {
          const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
          if (obj === null) {
            continue;
          }
          const go: string = asStr(obj['goto']);
          if (go !== '' && go !== 'av') {
            continue;
          }
          const item: VideoCardItem | null = parseStandardVideo(obj, 'rcmd_' + freshIdx, i);
          if (item !== null) {
            rawItems.push(item);
          }
        }
      }
    }

    // 应用「首页筛选」强力过滤引擎 + 黑名单
    const blockedMids: number[] = PrefsStore.loadBlockedMids();
    const blockedKws: string[] = PrefsStore.loadBlockedKeywords();
    let filtered: VideoCardItem[] = HomeFilterEngine.filterVideos(rawItems, cfg.homeFilter, blockedMids, blockedKws);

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
    const blockedMids: number[] = PrefsStore.loadBlockedMids();
    const blockedKws: string[] = PrefsStore.loadBlockedKeywords();
    const out: VideoCardItem[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const item: VideoCardItem | null = parseStandardVideo(obj, 'hot_' + page, i);
      if (item !== null && !isBlockedVideo(item, blockedMids, blockedKws)) {
        out.push(item);
      }
    }
    return { items: out, error: '' };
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
    return { items: out, error: '' };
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
    return { items: out, error: '' };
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
    return { items: out, error: '' };
  }

  static async fetchLiveList(page: number = 1, pageSize: number = 24): Promise<FeedResult> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-interface/v1/second/getUserRecommend',
      { 'page': String(page), 'page_size': String(pageSize), 'platform': 'web' }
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
    for (let i = 0; i < rawList.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
      if (obj === null) {
        continue;
      }
      const roomId: number = asNum(obj['roomid']);
      if (roomId <= 0) {
        continue;
      }
      const watched: Record<string, Object> | null = asObj(obj['watched_show']);
      const item: VideoCardItem = {
        id: 'live_' + roomId + '_' + page,
        bvid: '',
        aid: roomId,
        cid: roomId,
        title: Format.stripHtml(asStr(obj['title'])),
        cover: Format.imgUrl(asStr(obj['cover'] ?? obj['system_cover']), 640),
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
      };
      out.push(item);
    }
    return { items: out, error: '' };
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

  static async searchAll(keyword: string, page: number = 1): Promise<SearchResultBundle> {
    const kw: string = keyword.trim();
    if (kw === '') {
      return { videos: [], ups: [], error: '' };
    }
    const vRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/search/type',
      {
        'search_type': 'video',
        'keyword': kw,
        'page': String(page),
        'page_size': '20'
      }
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
          const item: VideoCardItem | null = parseStandardVideo(obj, 'sv_' + page, i);
          if (item !== null) {
            videos.push(item);
          }
        }
      }
    }

    const ups: SearchUpItem[] = [];
    if (page === 1) {
      const uRes: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/web-interface/wbi/search/type',
        {
          'search_type': 'bili_user',
          'keyword': kw,
          'page': '1',
          'page_size': '8'
        }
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
    }

    return {
      videos: videos,
      ups: ups,
      error: !vRes.ok && videos.length === 0 ? (vRes.message !== '' ? vRes.message : '搜索失败') : ''
    };
  }
}
