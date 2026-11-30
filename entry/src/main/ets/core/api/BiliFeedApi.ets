import { Format } from '../../common/Format';
import { BangumiCardItem, SearchUpItem, VideoCardItem } from '../../common/Types';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';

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
    const guestOnly: boolean = cfg.guestRcmdMode;
    let rawItems: VideoCardItem[] = [];

    if (cfg.useAppRcmd) {
      rawItems = await BiliFeedApi.fetchAppRecommendRaw(freshIdx, guestOnly);
    }

    if (rawItems.length === 0) {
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

  /** 拉取 B 站原生竖屏 Story 短视频流（app.bilibili.com/x/v2/feed/index/story），失败自动回退推荐流 */
  static async fetchStoryFeed(anchorAid: number = 0): Promise<FeedResult> {
    const params: Record<string, string> = {
      'build': '8430300',
      'mobi_app': 'android',
      'platform': 'android',
      'ps': '10',
      'vm': '1'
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
          const bvid: string = asStr(obj['bvid']);
          const aid: number = playerArgs !== null ? asNum(playerArgs['aid']) : asNum(obj['param']);
          const cid: number = playerArgs !== null ? asNum(playerArgs['cid']) : 0;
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
    if (out.length > 0) {
      return { items: out, error: '' };
    }
    // 兜底：若 Story 接口暂时限流或空列表，自动平滑降级到推荐流确保永不白屏
    return await BiliFeedApi.fetchRecommend(Math.max(1, anchorAid % 10 + 1), 12);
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

  /** 直播分区筛选列表（parentAreaId = 0 为推荐，其他为网游/手游/单机/娱乐/虚拟/电台等） */
  static async fetchLiveByArea(parentAreaId: number, page: number = 1, pageSize: number = 24): Promise<FeedResult> {
    if (parentAreaId <= 0) {
      return await BiliFeedApi.fetchLiveList(page, pageSize);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-interface/v1/second/getList',
      {
        'platform': 'web',
        'parent_area_id': String(parentAreaId),
        'area_id': '0',
        'page': String(page),
        'sort_type': 'online'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], error: res.message !== '' ? res.message : '加载分区直播失败' };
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
      out.push({
        id: 'live_a_' + parentAreaId + '_' + roomId + '_' + page,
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

    return {
      videos: videos,
      ups: ups,
      bangumis: bangumis,
      lives: lives,
      error: !vRes.ok && videos.length === 0 ? (vRes.message !== '' ? vRes.message : '搜索失败') : ''
    };
  }
}
