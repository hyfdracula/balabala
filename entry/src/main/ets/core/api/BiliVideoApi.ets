import { Format } from '../../common/Format';
import {
  AiOutlinePart,
  AiSummaryItem,
  CommentItem,
  PlayStreamBundle,
  VideoCardItem,
  VideoDetailModel,
  VideoPagePart,
  VideoStreamTrack
} from '../../common/Types';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { bvToAv } from '../net/Md5';
import { PrefsStore } from '../storage/PrefsStore';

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

export function qualityLabelOf(qn: number): string {
  if (qn === 127) {
    return '8K 超高清';
  }
  if (qn === 120) {
    return '4K 超清';
  }
  if (qn === 116) {
    return '1080P 60帧';
  }
  if (qn === 112) {
    return '1080P+ 高码率';
  }
  if (qn === 80) {
    return '1080P 高清';
  }
  if (qn === 64) {
    return '720P 高清';
  }
  if (qn === 32) {
    return '480P 清晰';
  }
  if (qn === 16) {
    return '360P 流畅';
  }
  return qn + 'P';
}

function parseDashTrack(raw: Record<string, Object>): VideoStreamTrack | null {
  const baseUrl: string = asStr(raw['baseUrl'] ?? raw['base_url']);
  if (baseUrl === '') {
    return null;
  }
  const backups: string[] = [];
  const rawBack = raw['backupUrl'] ?? raw['backup_url'];
  if (Array.isArray(rawBack)) {
    for (let i = 0; i < rawBack.length; i++) {
      const s: string = asStr(rawBack[i] as Object);
      if (s !== '') {
        backups.push(s);
      }
    }
  }
  const segBase: Record<string, Object> | null = asObj(raw['SegmentBase'] ?? raw['segment_base']);
  const idNum: number = asNum(raw['id']);
  return {
    id: idNum,
    label: qualityLabelOf(idNum),
    baseUrl: baseUrl,
    backupUrls: backups,
    bandwidth: asNum(raw['bandwidth'], 1000000),
    mimeType: asStr(raw['mimeType'] ?? raw['mime_type']),
    codecs: asStr(raw['codecs']),
    width: asNum(raw['width']),
    height: asNum(raw['height']),
    frameRate: asStr(raw['frameRate'] ?? raw['frame_rate']),
    initRange: segBase !== null ? asStr(segBase['Initialization'] ?? segBase['initialization']) : '',
    indexRange: segBase !== null ? asStr(segBase['indexRange'] ?? segBase['index_range']) : ''
  };
}

function parseCommentObj(raw: Record<string, Object>, oid: string, type: number, isTop: boolean): CommentItem | null {
  const rpid: string = asStr(raw['rpid_str'] ?? raw['rpid']);
  if (rpid === '') {
    return null;
  }
  const member: Record<string, Object> | null = asObj(raw['member']);
  const contentObj: Record<string, Object> | null = asObj(raw['content']);
  const levelInfo: Record<string, Object> | null = member !== null ? asObj(member['level_info']) : null;
  const replyCtrl: Record<string, Object> | null = asObj(raw['reply_control']);
  const upAction: Record<string, Object> | null = asObj(raw['up_action']);

  let isGoods: boolean = false;
  if (contentObj !== null) {
    const jumpUrl: Record<string, Object> | null = asObj(contentObj['jump_url']);
    if (jumpUrl !== null) {
      const jKeys: string[] = Object.keys(jumpUrl);
      for (let i = 0; i < jKeys.length; i++) {
        const entry: Record<string, Object> | null = asObj(jumpUrl[jKeys[i]]);
        const keyLow: string = jKeys[i].toLowerCase();
        if (keyLow.indexOf('taobao') >= 0 || keyLow.indexOf('jd.com') >= 0 ||
          keyLow.indexOf('mall.bilibili') >= 0 || keyLow.indexOf('pinduoduo') >= 0) {
          isGoods = true;
          break;
        }
        if (entry !== null) {
          const extra: Record<string, Object> | null = asObj(entry['extra']);
          if (extra !== null && (extra['goods_item_id'] !== undefined || extra['goods_cmpt_id'] !== undefined ||
            extra['is_word_search'] === false && asStr(entry['prefix_icon']).indexOf('goods') >= 0)) {
            isGoods = true;
            break;
          }
          if (asStr(entry['icon_position']) !== '' && asStr(entry['prefix_icon']).indexOf('shop') >= 0) {
            isGoods = true;
            break;
          }
        }
      }
    }
  }

  const blockGoods: boolean = PrefsStore.settings().blockGoodsComment;
  const subs: CommentItem[] = [];
  const rawSubs = raw['replies'];
  if (Array.isArray(rawSubs)) {
    for (let i = 0; i < rawSubs.length && i < 3; i++) {
      const subObj: Record<string, Object> | null = asObj(rawSubs[i] as Object);
      if (subObj !== null) {
        const subParsed: CommentItem | null = parseCommentObj(subObj, oid, type, false);
        if (subParsed !== null && (!blockGoods || subParsed.isGoods !== true)) {
          subs.push(subParsed);
        }
      }
    }
  }

  return {
    rpid: rpid,
    oid: oid,
    type: type,
    mid: member !== null ? asNum(member['mid']) : 0,
    uname: member !== null ? asStr(member['uname']) : '用户',
    avatar: member !== null ? Format.imgUrl(asStr(member['avatar']), 100) : '',
    level: levelInfo !== null ? asNum(levelInfo['current_level']) : 0,
    content: contentObj !== null ? asStr(contentObj['message']) : '',
    likeCount: asNum(raw['like']),
    replyCount: asNum(raw['rcount']),
    isLiked: asNum(raw['action']) === 1,
    ctime: asNum(raw['ctime']),
    location: replyCtrl !== null ? asStr(replyCtrl['location']) : '',
    isTop: isTop,
    isUpOwner: upAction !== null && upAction['like'] === true,
    subReplies: subs,
    isGoods: isGoods
  };
}

/**
 * 视频详情、流媒体 PlayUrl（DASH + MP4 兜底 + 直播流）、互动（赞/币/收藏/三连/稍后再看）、
 * 评论区与楼中楼、以及 B 站官方 AI 视频总结接口。
 */
export class BiliVideoApi {
  static async fetchDetail(bvid: string): Promise<VideoDetailModel | null> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/view',
      { 'bvid': bvid }
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    if (d === null) {
      return null;
    }
    const owner: Record<string, Object> | null = asObj(d['owner']);
    const stat: Record<string, Object> | null = asObj(d['stat']);
    const pages: VideoPagePart[] = [];
    const rawPages = d['pages'];
    if (Array.isArray(rawPages)) {
      for (let i = 0; i < rawPages.length; i++) {
        const p: Record<string, Object> | null = asObj(rawPages[i] as Object);
        if (p !== null) {
          pages.push({
            cid: asNum(p['cid']),
            page: asNum(p['page'], i + 1),
            part: asStr(p['part']),
            duration: asNum(p['duration'])
          });
        }
      }
    }
    return {
      bvid: asStr(d['bvid']),
      aid: asNum(d['aid']),
      cid: asNum(d['cid']),
      title: asStr(d['title']),
      desc: asStr(d['desc']),
      cover: Format.imgUrl(asStr(d['pic']), 960),
      duration: asNum(d['duration']),
      pubdate: asNum(d['pubdate']),
      tname: asStr(d['tname']),
      ownerMid: owner !== null ? asNum(owner['mid']) : 0,
      ownerName: owner !== null ? asStr(owner['name']) : '',
      ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 120) : '',
      viewCount: stat !== null ? asNum(stat['view']) : 0,
      danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
      replyCount: stat !== null ? asNum(stat['reply']) : 0,
      favoriteCount: stat !== null ? asNum(stat['favorite']) : 0,
      coinCount: stat !== null ? asNum(stat['coin']) : 0,
      shareCount: stat !== null ? asNum(stat['share']) : 0,
      likeCount: stat !== null ? asNum(stat['like']) : 0,
      pages: pages
    };
  }

  static async fetchPlayUrl(bvid: string, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    const tryLook: string = PrefsStore.settings().guest1080p ? '1' : '0';
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      {
        'bvid': bvid,
        'cid': String(cid),
        'qn': String(qn),
        'fnval': '4048',
        'fnver': '0',
        'fourk': '1',
        'try_look': tryLook,
        'web_location': '1315873'
      }
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    if (d === null) {
      return null;
    }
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
    }

    let durlUrl: string = '';
    const durl = d['durl'];
    if (Array.isArray(durl) && durl.length > 0) {
      const first: Record<string, Object> | null = asObj(durl[0] as Object);
      if (first !== null) {
        durlUrl = asStr(first['url']);
      }
    }

    // 若 DASH 与 durl 同时为空，回退请求一次 MP4 (fnval=1) 兜底确保一定能播
    if (dashVideos.length === 0 && durlUrl === '') {
      const mp4Res: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/player/wbi/playurl',
        { 'bvid': bvid, 'cid': String(cid), 'qn': String(qn), 'fnval': '1', 'platform': 'html5', 'high_quality': '1' }
      );
      if (mp4Res.ok && mp4Res.raw !== null) {
        const md: Record<string, Object> | null = asObj(mp4Res.raw['data']);
        const mdurl = md !== null ? md['durl'] : undefined;
        if (Array.isArray(mdurl) && mdurl.length > 0) {
          const first: Record<string, Object> | null = asObj(mdurl[0] as Object);
          if (first !== null) {
            durlUrl = asStr(first['url']);
          }
        }
      }
    }

    return {
      quality: asNum(d['quality'], qn),
      acceptQuality: acceptQ,
      acceptDescription: acceptDesc,
      durationMs: asNum(d['timelength']),
      dashVideos: dashVideos,
      dashAudios: dashAudios,
      durlFallbackUrl: durlUrl
    };
  }

  /** 拉取纯 MP4 可直播流（作为 AVPlayer 双重兜底与离线缓存源） */
  static async fetchDirectMp4Url(bvid: string, cid: number, qn: number = 64): Promise<string> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      {
        'bvid': bvid,
        'cid': String(cid),
        'qn': String(qn),
        'fnval': '1',
        'platform': 'html5',
        'high_quality': '1'
      }
    );
    if (!res.ok || res.raw === null) {
      return '';
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    const durl = d !== null ? d['durl'] : undefined;
    if (Array.isArray(durl) && durl.length > 0) {
      const first: Record<string, Object> | null = asObj(durl[0] as Object);
      if (first !== null) {
        return asStr(first['url']);
      }
    }
    return '';
  }

  /** 直播间播放流（优先 HLS m3u8 供 AVPlayer 原生流畅解码） */
  static async fetchLivePlayUrl(roomId: number, qn: number = 150): Promise<string> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-room/v2/index/getRoomPlayInfo',
      {
        'room_id': String(roomId),
        'protocol': '0,1',
        'format': '0,1,2',
        'codec': '0,1',
        'qn': String(qn),
        'platform': 'web'
      }
    );
    if (!res.ok || res.raw === null) {
      return '';
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const playurlInfo: Record<string, Object> | null = data !== null ? asObj(data['playurl_info']) : null;
    const playurl: Record<string, Object> | null = playurlInfo !== null ? asObj(playurlInfo['playurl']) : null;
    const streams = playurl !== null ? playurl['stream'] : undefined;
    if (!Array.isArray(streams)) {
      return '';
    }
    let fallbackFlv: string = '';
    for (let i = 0; i < streams.length; i++) {
      const st: Record<string, Object> | null = asObj(streams[i] as Object);
      if (st === null) {
        continue;
      }
      const proto: string = asStr(st['protocol_name']);
      const formats = st['format'];
      if (!Array.isArray(formats)) {
        continue;
      }
      for (let j = 0; j < formats.length; j++) {
        const fm: Record<string, Object> | null = asObj(formats[j] as Object);
        const codecs = fm !== null ? fm['codec'] : undefined;
        if (!Array.isArray(codecs) || codecs.length === 0) {
          continue;
        }
        const c0: Record<string, Object> | null = asObj(codecs[0] as Object);
        if (c0 === null) {
          continue;
        }
        const base: string = asStr(c0['base_url']);
        const infos = c0['url_info'];
        if (base !== '' && Array.isArray(infos) && infos.length > 0) {
          const info0: Record<string, Object> | null = asObj(infos[0] as Object);
          if (info0 !== null) {
            const full: string = asStr(info0['host']) + base + asStr(info0['extra']);
            if (proto === 'http_hls') {
              return full;
            }
            if (fallbackFlv === '') {
              fallbackFlv = full;
            }
          }
        }
      }
    }
    return fallbackFlv;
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
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['pubdate']),
        tname: asStr(obj['tname']),
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
    }
    return out;
  }

  static async likeVideo(bvid: string, like: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/archive/like',
      { 'bvid': bvid, 'like': like ? '1' : '2', 'csrf': csrf }
    );
    return res.ok;
  }

  static async coinVideo(bvid: string, multiply: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/coin/add',
      { 'bvid': bvid, 'multiply': String(multiply), 'select_like': '1', 'csrf': csrf }
    );
    return res.ok;
  }

  static async tripleVideo(bvid: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/archive/like/triple',
      { 'bvid': bvid, 'csrf': csrf }
    );
    return res.ok;
  }

  static async addWatchLater(bvid: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/toview/add',
      { 'bvid': bvid, 'csrf': csrf }
    );
    return res.ok;
  }

  static async favoriteVideo(aid: number, addMediaId: number, remove: boolean = false): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || aid <= 0 || addMediaId <= 0) {
      return false;
    }
    const params: Record<string, string> = {
      'rid': String(aid),
      'type': '2',
      'csrf': csrf
    };
    if (remove) {
      params['del_media_ids'] = String(addMediaId);
    } else {
      params['add_media_ids'] = String(addMediaId);
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/deal',
      params
    );
    return res.ok;
  }

  static async reportHeartbeat(bvid: string, cid: number, playedSec: number): Promise<void> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || bvid === '' || cid <= 0) {
      return;
    }
    await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/click-interface/web/heartbeat',
      {
        'bvid': bvid,
        'cid': String(cid),
        'played_time': String(Math.floor(playedSec)),
        'csrf': csrf
      }
    );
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
    const modelRes: Record<string, Object> | null = data !== null ? asObj(data['model_result']) : null;
    if (modelRes === null) {
      return null;
    }
    const summaryText: string = asStr(modelRes['summary']);
    const outline: AiOutlinePart[] = [];
    const rawOutline = modelRes['outline'];
    if (Array.isArray(rawOutline)) {
      for (let i = 0; i < rawOutline.length; i++) {
        const part: Record<string, Object> | null = asObj(rawOutline[i] as Object);
        if (part === null) {
          continue;
        }
        const pts: string[] = [];
        const rawPts = part['part_outline'];
        if (Array.isArray(rawPts)) {
          for (let j = 0; j < rawPts.length; j++) {
            const pObj: Record<string, Object> | null = asObj(rawPts[j] as Object);
            if (pObj !== null) {
              const txt: string = asStr(pObj['content']);
              if (txt !== '') {
                pts.push(txt);
              }
            }
          }
        }
        outline.push({
          title: asStr(part['title']),
          timestamp: asNum(part['timestamp']),
          points: pts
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
      updatedAt: Date.now()
    };
  }

  static async fetchComments(
    oid: string,
    type: number = 1,
    page: number = 1,
    sort: number = 2
  ): Promise<CommentItem[]> {
    const effectiveOid: string = (oid.startsWith('BV1') ? String(bvToAv(oid)) : oid);
    if (effectiveOid === '' || effectiveOid === '0') {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply',
      {
        'type': String(type),
        'oid': effectiveOid,
        'sort': String(sort),
        'pn': String(page),
        'ps': '20'
      }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return [];
    }
    const out: CommentItem[] = [];
    const seen: Set<string> = new Set<string>();
    const blockGoods: boolean = PrefsStore.settings().blockGoodsComment;
    if (page === 1) {
      const upper: Record<string, Object> | null = asObj(data['upper']);
      const topObj: Record<string, Object> | null = upper !== null ? asObj(upper['top']) : null;
      if (topObj !== null) {
        const parsedTop: CommentItem | null = parseCommentObj(topObj, effectiveOid, type, true);
        if (parsedTop !== null && !seen.has(parsedTop.rpid) && (!blockGoods || parsedTop.isGoods !== true)) {
          seen.add(parsedTop.rpid);
          out.push(parsedTop);
        }
      }
    }
    const replies = data['replies'];
    if (Array.isArray(replies)) {
      for (let i = 0; i < replies.length; i++) {
        const obj: Record<string, Object> | null = asObj(replies[i] as Object);
        if (obj !== null) {
          const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false);
          if (parsed !== null && !seen.has(parsed.rpid) && (!blockGoods || parsed.isGoods !== true)) {
            seen.add(parsed.rpid);
            out.push(parsed);
          }
        }
      }
    }
    return out;
  }

  static async fetchSubComments(oid: string, type: number, rootRpid: string, page: number = 1): Promise<CommentItem[]> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply/reply',
      {
        'type': String(type),
        'oid': oid,
        'root': rootRpid,
        'pn': String(page),
        'ps': '20'
      }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const replies = data !== null ? data['replies'] : undefined;
    if (!Array.isArray(replies)) {
      return [];
    }
    const out: CommentItem[] = [];
    for (let i = 0; i < replies.length; i++) {
      const obj: Record<string, Object> | null = asObj(replies[i] as Object);
      if (obj !== null) {
        const parsed: CommentItem | null = parseCommentObj(obj, oid, type, false);
        if (parsed !== null) {
          out.push(parsed);
        }
      }
    }
    return out;
  }

  static async likeComment(oid: string, type: number, rpid: string, like: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/reply/action',
      {
        'type': String(type),
        'oid': oid,
        'rpid': rpid,
        'action': like ? '1' : '0',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  static async postComment(oid: string, type: number, message: string, root: string = ''): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || message.trim() === '') {
      return false;
    }
    const form: Record<string, string> = {
      'type': String(type),
      'oid': oid,
      'message': message.trim(),
      'plat': '1',
      'csrf': csrf
    };
    if (root !== '') {
      form['root'] = root;
      form['parent'] = root;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(BILI_API_BASE + '/x/v2/reply/add', form);
    return res.ok;
  }
}
