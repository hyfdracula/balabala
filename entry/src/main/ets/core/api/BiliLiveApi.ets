import { LivePlayInfo, LiveQualityOption, LiveStreamCandidate } from '../../common/Types';
import { BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';
import { resolveLiveHostTier } from '../player/LiveStreamStrategyRules';
import { PrefsStore } from '../storage/PrefsStore';
import { asNum, asObj, asStr } from './BiliApiJson';

export function liveQualityLabelOf(qn: number): string {
  if (qn === 30000) {
    return '杜比';
  }
  if (qn === 20000) {
    return '4K';
  }
  if (qn === 15000) {
    return '2K';
  }
  if (qn === 10000) {
    return '原画';
  }
  if (qn === 400) {
    return '蓝光';
  }
  if (qn === 250) {
    return '超清';
  }
  if (qn === 150) {
    return '高清';
  }
  if (qn === 80) {
    return '流畅';
  }
  return qn > 0 ? (String(qn) + 'P') : '自动';
}

function isLivePcdnHost(url: string): boolean {
  if (NetUtil.isPcdnUrl(url)) {
    return true;
  }
  const low: string = url.toLowerCase();
  if (/^https?:\/\/[^\/]*\.bilivideo\.(?:cn|com):\d+/i.test(low)) {
    return true;
  }
  return false;
}

function liveHostRank(url: string): number {
  const host: string = NetUtil.extractHost(url);
  const directCell: boolean = PrefsStore.settings().biliDirectTraffic && NetUtil.isCellular();
  return resolveLiveHostTier({
    url: url,
    host: host,
    blacklisted: NetUtil.isHostBlacklisted(url),
    slow: NetUtil.isHostSlow(url),
    pcdn: isLivePcdnHost(url),
    directCellMode: directCell,
    directWhitelist: directCell && NetUtil.isDirectTrafficWhitelistHost(url)
  });
}

function sortLiveBucket(list: LiveStreamCandidate[]): LiveStreamCandidate[] {
  const edge: LiveStreamCandidate[] = [];
  const gotcha: LiveStreamCandidate[] = [];
  const slow: LiveStreamCandidate[] = [];
  const pcdn: LiveStreamCandidate[] = [];
  const bad: LiveStreamCandidate[] = [];
  for (let i = 0; i < list.length; i++) {
    const rank: number = liveHostRank(list[i].url);
    if (rank === 0) {
      edge.push(list[i]);
    } else if (rank === 1) {
      gotcha.push(list[i]);
    } else if (rank === 2) {
      slow.push(list[i]);
    } else if (rank === 3) {
      pcdn.push(list[i]);
    } else {
      bad.push(list[i]);
    }
  }
  return edge.concat(gotcha).concat(slow).concat(pcdn).concat(bad);
}

export class BiliLiveApi {
  /**
   * 直播间多协议/多 CDN 候选流信息：
   * - 携带 live.bilibili.com Referer/Origin 与 buvid，避免风控空流与 403；
   * - 校验 live_status，精准区分未开播 / 轮播 / 流不可用；
   * - 优先 AVC (H.264) 并按「HLS fMP4 -> HLS TS -> HTTP-FLV」跨协议交错排序备用主机：
   *   API 26 实测 HTTP-FLV 直播正片在 HiPlayer SetFlvObs 报「no duration water line」后仅以不足 1s 缓存起播，
   *   起播约 1~2s 即触发 HiPlayer BUFFERING_START PAUSE 停顿数秒（#865）；HLS fMP4 默认 4MB 缓存 + 1s 分片
   *   可持续稳定播放，故以 HLS fMP4 为主线，HTTP-FLV 退居跨协议备用，同时按直连区域边缘节点优先于 gotcha 302 节点排序。
   */
  static async fetchLivePlayInfo(roomId: number, qn: number = 150): Promise<LivePlayInfo> {
    const emptyInfo: LivePlayInfo = {
      roomId: roomId,
      liveStatus: 0,
      currentQn: qn,
      qualities: [],
      candidates: [],
      errorMsg: ''
    };
    if (roomId <= 0) {
      emptyInfo.errorMsg = '无效的直播间号';
      return emptyInfo;
    }
    await BiliHttp.ensureBuvid();
    const liveHeaders: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    const reqParams: Record<string, string> = {
      'room_id': String(roomId),
      'protocol': '0,1',
      'format': '0,1,2',
      'codec': '0,1',
      'qn': String(qn),
      'platform': 'web',
      'ptype': '8'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-room/v2/index/getRoomPlayInfo',
      reqParams,
      liveHeaders
    );
    // 登录态接口异常时自动降级游客态再拉一次，防止过期 Cookie 导致直播流空返回
    if ((!res.ok || res.raw === null) && BiliHttp.hasLoginCookie()) {
      const guestHeaders: Record<string, string> = {
        'referer': 'https://live.bilibili.com/' + String(roomId),
        'origin': 'https://live.bilibili.com',
        '__guest__': '1'
      };
      res = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v2/index/getRoomPlayInfo',
        reqParams,
        guestHeaders
      );
    }
    if (!res.ok || res.raw === null) {
      emptyInfo.errorMsg = res.message !== '' ? ('获取直播流失败：' + res.message) : '获取直播流失败，请稍后重试';
      return emptyInfo;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      emptyInfo.errorMsg = '直播间信息为空';
      return emptyInfo;
    }
    const realRoomId: number = asNum(data['room_id'], roomId);
    const liveStatus: number = asNum(data['live_status'], 0);
    const ownerMid: number = asNum(data['uid'], 0);
    const playurlInfo: Record<string, Object> | null = asObj(data['playurl_info']);
    const playurl: Record<string, Object> | null = playurlInfo !== null ? asObj(playurlInfo['playurl']) : null;
    const streams = playurl !== null ? playurl['stream'] : undefined;

    const qnDescMap: Map<number, string> = new Map<number, string>();
    const rawQnDesc = playurl !== null ? playurl['g_qn_desc'] : undefined;
    if (Array.isArray(rawQnDesc)) {
      for (let i = 0; i < rawQnDesc.length; i++) {
        const qObj: Record<string, Object> | null = asObj(rawQnDesc[i] as Object);
        if (qObj !== null) {
          const qVal: number = asNum(qObj['qn']);
          const qText: string = asStr(qObj['desc']);
          if (qVal > 0 && qText !== '') {
            qnDescMap.set(qVal, qText);
          }
        }
      }
    }

    if (!Array.isArray(streams) || streams.length === 0) {
      let statusMsg: string = '当前直播间未开播或流地址不可用';
      if (liveStatus === 0) {
        statusMsg = '主播暂未开播';
      } else if (liveStatus === 2) {
        statusMsg = '当前直播间处于轮播状态，暂无实时流';
      }
      return {
        roomId: realRoomId,
        liveStatus: liveStatus,
        currentQn: qn,
        qualities: [],
        candidates: [],
        errorMsg: statusMsg,
        ownerMid: ownerMid > 0 ? ownerMid : undefined
      };
    }

    const flvAvc: LiveStreamCandidate[] = [];
    const fmp4Avc: LiveStreamCandidate[] = [];
    const tsAvc: LiveStreamCandidate[] = [];
    const flvHevc: LiveStreamCandidate[] = [];
    const fmp4Hevc: LiveStreamCandidate[] = [];
    const tsHevc: LiveStreamCandidate[] = [];
    const otherList: LiveStreamCandidate[] = [];
    const acceptQnSet: Set<number> = new Set<number>();
    let resolvedCurQn: number = 0;

    for (let i = 0; i < streams.length; i++) {
      const st: Record<string, Object> | null = asObj(streams[i] as Object);
      if (st === null) {
        continue;
      }
      const proto: string = asStr(st['protocol_name']).toLowerCase();
      const formats = st['format'];
      if (!Array.isArray(formats)) {
        continue;
      }
      for (let j = 0; j < formats.length; j++) {
        const fm: Record<string, Object> | null = asObj(formats[j] as Object);
        if (fm === null) {
          continue;
        }
        const fmtName: string = asStr(fm['format_name']).toLowerCase();
        const codecs = fm['codec'];
        if (!Array.isArray(codecs)) {
          continue;
        }
        for (let k = 0; k < codecs.length; k++) {
          const cObj: Record<string, Object> | null = asObj(codecs[k] as Object);
          if (cObj === null) {
            continue;
          }
          const codecName: string = asStr(cObj['codec_name']).toLowerCase();
          const curQn: number = asNum(cObj['current_qn'], qn);
          if (resolvedCurQn <= 0 && curQn > 0) {
            resolvedCurQn = curQn;
          }
          const acceptRaw = cObj['accept_qn'];
          if (Array.isArray(acceptRaw)) {
            for (let a = 0; a < acceptRaw.length; a++) {
              const aq: number = asNum(acceptRaw[a] as Object);
              if (aq > 0) {
                acceptQnSet.add(aq);
              }
            }
          }
          const base: string = asStr(cObj['base_url']);
          const infos = cObj['url_info'];
          if (base === '' || !Array.isArray(infos) || infos.length === 0) {
            continue;
          }
          for (let u = 0; u < infos.length; u++) {
            const infoObj: Record<string, Object> | null = asObj(infos[u] as Object);
            if (infoObj === null) {
              continue;
            }
            const host: string = asStr(infoObj['host']);
            const extra: string = asStr(infoObj['extra']);
            if (host === '') {
              continue;
            }
            const full: string = host + base + extra;
            const cand: LiveStreamCandidate = {
              url: full,
              protocol: proto,
              format: fmtName,
              codec: codecName,
              qn: curQn,
              host: host
            };
            const isAvc: boolean = codecName === 'avc' || codecName === 'h264';
            const isHevc: boolean = codecName === 'hevc' || codecName === 'h265';
            if (proto === 'http_stream' && fmtName === 'flv') {
              if (isAvc) {
                flvAvc.push(cand);
              } else if (isHevc) {
                flvHevc.push(cand);
              } else {
                otherList.push(cand);
              }
            } else if (proto === 'http_hls' && fmtName === 'fmp4') {
              if (isAvc) {
                fmp4Avc.push(cand);
              } else if (isHevc) {
                fmp4Hevc.push(cand);
              } else {
                otherList.push(cand);
              }
            } else if (proto === 'http_hls' && fmtName === 'ts') {
              if (isAvc) {
                tsAvc.push(cand);
              } else if (isHevc) {
                tsHevc.push(cand);
              } else {
                otherList.push(cand);
              }
            } else {
              otherList.push(cand);
            }
          }
        }
      }
    }

    const sFlvAvc: LiveStreamCandidate[] = sortLiveBucket(flvAvc);
    const sFmp4Avc: LiveStreamCandidate[] = sortLiveBucket(fmp4Avc);
    const sTsAvc: LiveStreamCandidate[] = sortLiveBucket(tsAvc);
    const sFlvHevc: LiveStreamCandidate[] = sortLiveBucket(flvHevc);
    const sFmp4Hevc: LiveStreamCandidate[] = sortLiveBucket(fmp4Hevc);
    const sTsHevc: LiveStreamCandidate[] = sortLiveBucket(tsHevc);
    const sOther: LiveStreamCandidate[] = sortLiveBucket(otherList);

    const ordered: LiveStreamCandidate[] = [];
    const seenUrls: Set<string> = new Set<string>();
    const addCand = (c: LiveStreamCandidate | undefined): void => {
      if (c !== undefined && c.url !== '' && !seenUrls.has(c.url) && ordered.length < 10) {
        seenUrls.add(c.url);
        ordered.push(c);
      }
    };

    // 第一轮跨协议交错：主 HLS-fMP4 -> 备用 HLS-TS -> 末位 HTTP-FLV；规避 API 26 FLV 直播浅缓存起播后 1~2s 自动缓冲停顿/异常（#865）
    // 主协议 HLS fMP4 保持 4MB 默认缓存与 1s 分片，异常 1 跳即跨协议容灾
    const primaryBuckets: LiveStreamCandidate[][] = [sFmp4Avc, sTsAvc, sFlvAvc];
    for (let slot = 0; slot < 2; slot++) {
      for (let b = 0; b < primaryBuckets.length; b++) {
        if (slot < primaryBuckets[b].length) {
          addCand(primaryBuckets[b][slot]);
        }
      }
    }
    // 补充剩余 AVC 备用节点
    for (let b = 0; b < primaryBuckets.length; b++) {
      for (let idx = 2; idx < primaryBuckets[b].length; idx++) {
        addCand(primaryBuckets[b][idx]);
      }
    }
    // 兜底 HEVC 节点（适配部分 4K/杜比仅下发 HEVC 流的直播间）
    const hevcBuckets: LiveStreamCandidate[][] = [sFmp4Hevc, sTsHevc, sFlvHevc, sOther];
    for (let b = 0; b < hevcBuckets.length; b++) {
      for (let idx = 0; idx < hevcBuckets[b].length; idx++) {
        addCand(hevcBuckets[b][idx]);
      }
    }

    // 蜂窝定向流量模式下，确保跨协议合并后全部白名单官方域名（*.bilivideo.com）严格排在非白名单/PCDN 兜底节点之前
    if (PrefsStore.settings().biliDirectTraffic && NetUtil.isCellular() && ordered.length > 1) {
      const wlCands: LiveStreamCandidate[] = [];
      const fbCands: LiveStreamCandidate[] = [];
      for (let i = 0; i < ordered.length; i++) {
        if (liveHostRank(ordered[i].url) <= 2) {
          wlCands.push(ordered[i]);
        } else {
          fbCands.push(ordered[i]);
        }
      }
      if (wlCands.length > 0 && fbCands.length > 0) {
        ordered.length = 0;
        for (let i = 0; i < wlCands.length; i++) {
          ordered.push(wlCands[i]);
        }
        for (let i = 0; i < fbCands.length; i++) {
          ordered.push(fbCands[i]);
        }
      }
    }

    const qnNums: number[] = Array.from(acceptQnSet);
    qnNums.sort((a: number, b: number) => b - a);
    const qualities: LiveQualityOption[] = [];
    for (let i = 0; i < qnNums.length; i++) {
      const qv: number = qnNums[i];
      const desc: string = qnDescMap.get(qv) ?? liveQualityLabelOf(qv);
      qualities.push({ qn: qv, desc: desc });
    }

    const finalQn: number = ordered.length > 0 && ordered[0].qn > 0
      ? ordered[0].qn
      : (resolvedCurQn > 0 ? resolvedCurQn : qn);
    let errText: string = '';
    if (ordered.length === 0) {
      if (liveStatus === 0) {
        errText = '主播暂未开播';
      } else if (liveStatus === 2) {
        errText = '当前直播间处于轮播状态，暂无实时流';
      } else {
        errText = '当前直播间暂无可用播放线路';
      }
    }
    return {
      roomId: realRoomId,
      liveStatus: liveStatus,
      currentQn: finalQn,
      qualities: qualities,
      candidates: ordered,
      errorMsg: errText,
      ownerMid: ownerMid > 0 ? ownerMid : undefined
    };
  }

  /** 直播间单地址便捷封装（默认返回最优候选；投屏等场景可要求优先 HLS m3u8） */
  static async fetchLivePlayUrl(roomId: number, qn: number = 150, preferHls: boolean = false): Promise<string> {
    const urls: string[] = await BiliLiveApi.fetchLiveCastUrls(roomId, qn, preferHls);
    return urls.length > 0 ? urls[0] : '';
  }

  /** 直播间投屏多候选流列表（优先 HLS TS m3u8，兼容标准 DLNA / Cast+，保留其余候选作故障转移） */
  static async fetchLiveCastUrls(roomId: number, qn: number = 150, preferHls: boolean = true): Promise<string[]> {
    const info: LivePlayInfo = await BiliLiveApi.fetchLivePlayInfo(roomId, qn);
    if (info.candidates.length === 0) {
      return [];
    }
    const out: string[] = [];
    if (preferHls) {
      for (let i = 0; i < info.candidates.length; i++) {
        if (info.candidates[i].protocol === 'http_hls' && info.candidates[i].format === 'ts') {
          if (out.indexOf(info.candidates[i].url) < 0) {
            out.push(info.candidates[i].url);
          }
        }
      }
      for (let i = 0; i < info.candidates.length; i++) {
        if (info.candidates[i].protocol === 'http_hls' && out.indexOf(info.candidates[i].url) < 0) {
          out.push(info.candidates[i].url);
        }
      }
    }
    for (let i = 0; i < info.candidates.length; i++) {
      if (out.indexOf(info.candidates[i].url) < 0) {
        out.push(info.candidates[i].url);
      }
    }
    return out;
  }
}
