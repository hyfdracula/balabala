import { VideoBgmTrack, VideoCardItem } from '../../common/Types';
import { asNum, asObj, asStr } from './BiliApiJson';

/**
 * 发现视频音乐（视频 BGM 识别与音乐详情）纯逻辑辅助与响应解析（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 兼容 `/x/copyright-music-publicity/bgm/multiple/music`（多首配乐与封面/歌手）与 `/x/player/wbi/v2` 的 `bgm_info`（兜底单曲）；
 * - 乱序到达时幂等合并去重并补齐封面、歌手与官方详情跳转链接，杜绝重复条目或闪屏重排；
 * - 提供设置开关门控（默认关闭保留既有简洁详情页，开启后按需拉取并展示入口）与音乐详情/同款视频解析。
 */

export const API_PATH_BGM_MULTIPLE: string = '/x/copyright-music-publicity/bgm/multiple/music';
export const API_PATH_BGM_DETAIL: string = '/x/copyright-music-publicity/bgm/detail';
export const API_PATH_BGM_RECOMMEND: string = '/x/copyright-music-publicity/bgm/recommend_list';
export const BGM_DETAIL_H5_BASE: string = 'https://music.bilibili.com/h5/music-detail';

export interface VideoBgmArtist {
  mid: number;
  name: string;
  face: string;
  identity: string;
}

export interface VideoBgmDetail {
  musicId: string;
  title: string;
  originArtist: string;
  album: string;
  coverUrl: string;
  musicSource: string;
  publishDate: string;
  listenPv: number;
  relationCount: number;
  wishCount: number;
  musicRank: string;
  recreationRank: string;
  mvBvid: string;
  mvAid: number;
  mvCid: number;
  artists: VideoBgmArtist[];
  commentOid: number;
  commentCount: number;
}

/** 规范化 BGM 封面与头像链接：补全 https 并按需追加 hdslb 缩放后缀 */
export function normalizeBgmImgUrl(raw: string, widthPx: number = 240): string {
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return '';
  }
  let url: string = trimmed;
  if (url.startsWith('//')) {
    url = 'https:' + url;
  } else if (url.startsWith('http://')) {
    url = 'https://' + url.substring(7);
  }
  if (widthPx > 0 && url.indexOf('hdslb.com') >= 0 && url.indexOf('@') < 0 && url.indexOf('?') < 0) {
    const low: string = url.toLowerCase();
    if (!low.endsWith('.gif')) {
      url = url + '@' + String(Math.floor(widthPx)) + 'w.webp';
    }
  }
  return url;
}

/** 清洗官方 bgm_info 返回的「发现《歌名》」外层包装，提取纯净歌曲名 */
export function normalizeBgmTitle(rawTitle: string): string {
  let clean: string = rawTitle.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('发现《') && clean.endsWith('》') && clean.length > 4) {
    clean = clean.substring(3, clean.length - 1).trim();
  } else if (clean.startsWith('发现视频音乐')) {
    clean = clean.substring(6).replace(/^[\s:：·\-—]+/, '').trim();
    if (clean.startsWith('《') && clean.endsWith('》') && clean.length > 2) {
      clean = clean.substring(1, clean.length - 1).trim();
    }
  } else if (clean.startsWith('《') && clean.endsWith('》') && clean.length > 2) {
    // 仅当首尾成对且内部不含配对的闭书名号时去壳，避免误拆「《A》与《B》」
    const inner: string = clean.substring(1, clean.length - 1);
    if (inner.indexOf('》') < 0) {
      clean = inner.trim();
    }
  }
  return clean;
}

/** 统一构造官方风格单曲展示文案「发现《歌名》」 */
export function formatBgmDisplayTitle(rawTitle: string): string {
  const clean: string = normalizeBgmTitle(rawTitle);
  if (clean === '') {
    return '';
  }
  return '发现《' + clean + '》';
}

/** 构造或规范化官方音乐详情 H5 链接（兜底支持站内网页查阅） */
export function buildBgmJumpUrl(
  musicId: string,
  aid: number,
  cid: number,
  rawJumpUrl: string = ''
): string {
  const raw: string = rawJumpUrl.trim();
  if (raw !== '') {
    if (raw.startsWith('//')) {
      return 'https:' + raw;
    }
    if (raw.startsWith('http://')) {
      return 'https://' + raw.substring(7);
    }
    if (raw.startsWith('https://')) {
      return raw;
    }
  }
  const cleanId: string = musicId.trim();
  if (cleanId === '') {
    return '';
  }
  let url: string = BGM_DETAIL_H5_BASE + '?music_id=' + encodeURIComponent(cleanId);
  if (cid > 0) {
    url += '&cid=' + String(Math.floor(cid));
  }
  if (aid > 0) {
    url += '&aid=' + String(Math.floor(aid));
  }
  url += '&na_close_hide=1';
  return url;
}

/** 解析 `/x/player/wbi/v2` 响应 `data.bgm_info` */
export function parseBgmTrackFromPlayerV2(
  rawBgmObj: Object | undefined | null,
  aid: number,
  cid: number
): VideoBgmTrack | null {
  const obj: Record<string, Object> | null = asObj(rawBgmObj);
  if (obj === null) {
    return null;
  }
  const musicId: string = asStr(obj['music_id']).trim();
  const rawTitle: string = asStr(obj['music_title']).trim();
  const title: string = normalizeBgmTitle(rawTitle);
  if (musicId === '' && title === '') {
    return null;
  }
  const safeTitle: string = title !== '' ? title : musicId;
  const actor: string = asStr(obj['actor'] ?? obj['origin_artist']).trim();
  const coverUrl: string = normalizeBgmImgUrl(asStr(obj['cover_url'] ?? obj['mv_cover']), 240);
  const jumpUrl: string = buildBgmJumpUrl(musicId, aid, cid, asStr(obj['jump_url']));
  return {
    musicId: musicId,
    title: safeTitle,
    displayTitle: formatBgmDisplayTitle(safeTitle),
    actor: actor,
    coverUrl: coverUrl,
    jumpUrl: jumpUrl
  };
}

/** 解析 `/x/copyright-music-publicity/bgm/multiple/music` 响应列表 */
export function parseBgmMultipleTracks(
  rawResponse: Record<string, Object> | null,
  aid: number,
  cid: number
): VideoBgmTrack[] {
  if (rawResponse === null) {
    return [];
  }
  const data: Record<string, Object> | null = asObj(rawResponse['data']);
  if (data === null) {
    return [];
  }
  const rawList: Object | undefined = data['list'];
  if (!Array.isArray(rawList)) {
    return [];
  }
  const out: VideoBgmTrack[] = [];
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < rawList.length; i++) {
    const item: Record<string, Object> | null = asObj(rawList[i] as Object);
    if (item === null) {
      continue;
    }
    const musicId: string = asStr(item['music_id']).trim();
    const rawTitle: string = asStr(item['music_title']).trim();
    const title: string = normalizeBgmTitle(rawTitle);
    if (musicId === '' && title === '') {
      continue;
    }
    const key: string = musicId !== '' ? ('id:' + musicId.toLowerCase()) : ('t:' + title.toLowerCase());
    if (seenKeys.has(key)) {
      continue;
    }
    seenKeys.add(key);
    const safeTitle: string = title !== '' ? title : musicId;
    const actor: string = asStr(item['actor']).trim();
    const coverUrl: string = normalizeBgmImgUrl(asStr(item['cover_url']), 240);
    const jumpUrl: string = buildBgmJumpUrl(musicId, aid, cid, asStr(item['jump_url']));
    out.push({
      musicId: musicId,
      title: safeTitle,
      displayTitle: formatBgmDisplayTitle(safeTitle),
      actor: actor,
      coverUrl: coverUrl,
      jumpUrl: jumpUrl
    });
  }
  return out;
}

function bgmDedupKey(track: VideoBgmTrack): string {
  const id: string = track.musicId.trim().toLowerCase();
  if (id !== '') {
    return 'id:' + id;
  }
  return 't:' + normalizeBgmTitle(track.title).toLowerCase();
}

function mergeSingleTrack(base: VideoBgmTrack, extra: VideoBgmTrack): VideoBgmTrack {
  const musicId: string = base.musicId !== '' ? base.musicId : extra.musicId;
  const title: string = base.title !== '' ? base.title : extra.title;
  const displayTitle: string = base.displayTitle !== '' ? base.displayTitle : formatBgmDisplayTitle(title);
  const actor: string = base.actor !== '' ? base.actor : extra.actor;
  const coverUrl: string = base.coverUrl !== '' ? base.coverUrl : extra.coverUrl;
  const jumpUrl: string = extra.jumpUrl !== '' && base.jumpUrl === ''
    ? extra.jumpUrl
    : (base.jumpUrl !== '' ? base.jumpUrl : extra.jumpUrl);
  return {
    musicId: musicId,
    title: title,
    displayTitle: displayTitle,
    actor: actor,
    coverUrl: coverUrl,
    jumpUrl: jumpUrl
  };
}

/**
 * 合并来自 `multiple/music`（主数据源）与 `player/wbi/v2 bgm_info`（兜底数据源）的配乐列表：
 * - 无论两路异步请求谁先返回，均保持主列表顺序且无重复条目；
 * - 同曲目自动合并补全缺失的封面、歌手与官方详情链接。
 */
export function mergeVideoBgmTrackLists(
  primary: VideoBgmTrack[],
  secondary: VideoBgmTrack[]
): VideoBgmTrack[] {
  const out: VideoBgmTrack[] = [];
  const keyToIdx: Map<string, number> = new Map<string, number>();

  const ingest = (list: VideoBgmTrack[]): void => {
    for (let i = 0; i < list.length; i++) {
      const cur: VideoBgmTrack = list[i];
      const key: string = bgmDedupKey(cur);
      if (key === 't:') {
        continue;
      }
      const existingIdx: number | undefined = keyToIdx.get(key);
      if (existingIdx !== undefined) {
        out[existingIdx] = mergeSingleTrack(out[existingIdx], cur);
      } else {
        keyToIdx.set(key, out.length);
        out.push({
          musicId: cur.musicId,
          title: cur.title,
          displayTitle: cur.displayTitle !== '' ? cur.displayTitle : formatBgmDisplayTitle(cur.title),
          actor: cur.actor,
          coverUrl: cur.coverUrl,
          jumpUrl: cur.jumpUrl
        });
      }
    }
  };

  ingest(primary);
  ingest(secondary);
  return out;
}

/** 解析 `/x/copyright-music-publicity/bgm/detail` 响应 */
export function parseBgmDetailPayload(
  rawResponse: Record<string, Object> | null,
  fallbackMusicId: string
): VideoBgmDetail | null {
  if (rawResponse === null) {
    return null;
  }
  const d: Record<string, Object> | null = asObj(rawResponse['data']);
  if (d === null) {
    return null;
  }
  const rawTitle: string = asStr(d['music_title']).trim();
  const title: string = normalizeBgmTitle(rawTitle);
  if (title === '' && fallbackMusicId.trim() === '') {
    return null;
  }
  const originArtist: string = asStr(d['origin_artist']).trim() !== ''
    ? asStr(d['origin_artist']).trim()
    : asStr(d['origin_artist_list']).trim();

  const artists: VideoBgmArtist[] = [];
  const seenMids: Set<number> = new Set<number>();
  const rawArtists: Object | undefined = Array.isArray(d['artists']) ? d['artists'] : d['artists_list'];
  if (Array.isArray(rawArtists)) {
    for (let i = 0; i < rawArtists.length; i++) {
      const ao: Record<string, Object> | null = asObj(rawArtists[i] as Object);
      if (ao === null) {
        continue;
      }
      const mid: number = Math.max(0, Math.floor(asNum(ao['mid'])));
      const name: string = asStr(ao['name']).trim();
      if (name === '' && mid <= 0) {
        continue;
      }
      if (mid > 0) {
        if (seenMids.has(mid)) {
          continue;
        }
        seenMids.add(mid);
      }
      artists.push({
        mid: mid,
        name: name !== '' ? name : ('UID ' + String(mid)),
        face: normalizeBgmImgUrl(asStr(ao['face']), 96),
        identity: asStr(ao['identity']).trim()
      });
    }
  }

  const commentObj: Record<string, Object> | null = asObj(d['music_comment']);
  const mvBvid: string = asStr(d['mv_bvid']).trim();
  const mvAid: number = Math.max(0, Math.floor(asNum(d['mv_aid'])));
  const mvCid: number = Math.max(0, Math.floor(asNum(d['mv_cid'])));

  return {
    musicId: fallbackMusicId.trim(),
    title: title !== '' ? title : fallbackMusicId.trim(),
    originArtist: originArtist,
    album: asStr(d['album']).trim(),
    coverUrl: normalizeBgmImgUrl(asStr(d['mv_cover']), 360),
    musicSource: asStr(d['music_source']).trim(),
    publishDate: asStr(d['music_publish']).trim(),
    listenPv: Math.max(0, Math.floor(asNum(d['listen_pv']))),
    relationCount: Math.max(0, Math.floor(asNum(d['music_relation']))),
    wishCount: Math.max(0, Math.floor(asNum(d['wish_count']))),
    musicRank: asStr(d['music_rank']).trim(),
    recreationRank: asStr(d['recreation_rank']).trim(),
    mvBvid: mvBvid,
    mvAid: mvAid,
    mvCid: mvCid,
    artists: artists,
    commentOid: commentObj !== null ? Math.max(0, Math.floor(asNum(commentObj['oid']))) : 0,
    commentCount: commentObj !== null ? Math.max(0, Math.floor(asNum(commentObj['nums']))) : 0
  };
}

/** 解析 `/x/copyright-music-publicity/bgm/recommend_list` 响应为标准 VideoCardItem 列表 */
export function parseBgmRecommendVideos(
  rawResponse: Record<string, Object> | null,
  maxItems: number = 36
): VideoCardItem[] {
  if (rawResponse === null) {
    return [];
  }
  const d: Record<string, Object> | null = asObj(rawResponse['data']);
  if (d === null) {
    return [];
  }
  const rawList: Object | undefined = d['list'];
  if (!Array.isArray(rawList)) {
    return [];
  }
  const limit: number = Math.max(1, Math.floor(maxItems));
  const out: VideoCardItem[] = [];
  const seenBvids: Set<string> = new Set<string>();
  for (let i = 0; i < rawList.length && out.length < limit; i++) {
    const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
    if (obj === null) {
      continue;
    }
    const bvid: string = asStr(obj['bvid']).trim();
    const aid: number = Math.max(0, Math.floor(asNum(obj['aid'])));
    if (bvid === '') {
      continue;
    }
    if (seenBvids.has(bvid)) {
      continue;
    }
    seenBvids.add(bvid);
    const cid: number = Math.max(0, Math.floor(asNum(obj['cid'])));
    const coverMark: Record<string, Object> | null = asObj(obj['cover_mark']);
    const coverMarkName: string = coverMark !== null ? asStr(coverMark['name']).trim() : '';
    const label: string = asStr(obj['label']).trim();
    const badgeText: string = coverMarkName !== '' ? coverMarkName : label;
    out.push({
      id: bvid,
      bvid: bvid,
      aid: aid,
      cid: cid,
      title: asStr(obj['title']).trim(),
      cover: normalizeBgmImgUrl(asStr(obj['cover']), 480),
      ownerName: asStr(obj['up_nick_name']).trim(),
      ownerMid: Math.max(0, Math.floor(asNum(obj['mid']))),
      ownerFace: '',
      viewCount: Math.max(0, Math.floor(asNum(obj['play']))),
      danmakuCount: Math.max(0, Math.floor(asNum(obj['danmu']))),
      likeCount: 0,
      duration: Math.max(0, Math.floor(asNum(obj['duration']))),
      pubdate: 0,
      tname: asStr(obj['sub_tag_name']).trim(),
      badgeText: badgeText,
      isLive: false,
      roomId: 0,
      progressSec: 0,
      tid: Math.max(0, Math.floor(asNum(obj['tid']))) || undefined
    });
  }
  return out;
}

/** 是否允许发起 `/x/copyright-music-publicity/bgm/multiple/music` 额外网络请求（默认关闭开关时零多余请求） */
export function shouldFetchVideoBgmList(
  enabled: boolean,
  isLive: boolean,
  aid: number,
  cid: number
): boolean {
  return enabled && !isLive && aid > 0 && cid > 0;
}

/** 是否应在视频详情页显示「发现视频音乐」入口（受设置开关门控，默认关闭保持既有行为） */
export function shouldShowVideoBgmEntry(
  enabled: boolean,
  isLive: boolean,
  tracks: VideoBgmTrack[]
): boolean {
  return enabled && !isLive && tracks.length > 0;
}

/** 构造详情页「发现视频音乐」主文案（对齐官方「发现《歌名》」风格，多首时附带首数） */
export function formatBgmEntryLabel(tracks: VideoBgmTrack[]): string {
  if (tracks.length === 0) {
    return '';
  }
  const first: VideoBgmTrack = tracks[0];
  const base: string = formatBgmDisplayTitle(first.title !== '' ? first.title : first.displayTitle);
  if (base === '') {
    return tracks.length > 1 ? ('发现视频音乐 · 共 ' + String(tracks.length) + ' 首') : '发现视频音乐';
  }
  if (tracks.length === 1) {
    return base;
  }
  return base + ' 等 ' + String(tracks.length) + ' 首';
}

/** 构造详情页「发现视频音乐」副文案（明确标注「发现视频音乐」及演唱者/曲目概览） */
export function formatBgmEntrySubtitle(tracks: VideoBgmTrack[]): string {
  if (tracks.length === 0) {
    return '';
  }
  if (tracks.length === 1) {
    const actor: string = tracks[0].actor.trim();
    return actor !== '' ? ('发现视频音乐 · ' + actor) : '发现视频音乐 · 点击查看曲目与同款视频';
  }
  const names: string[] = [];
  for (let i = 0; i < tracks.length && names.length < 3; i++) {
    const t: string = tracks[i].title.trim();
    if (t !== '' && names.indexOf(t) < 0) {
      names.push(t);
    }
  }
  if (names.length > 1) {
    return '发现视频音乐 · ' + names.join(' / ');
  }
  return '发现视频音乐 · 共 ' + String(tracks.length) + ' 首配乐';
}

/** 构造点击「搜原曲」时的站内搜索关键词 */
export function buildBgmSearchKeyword(title: string, artist: string): string {
  const cleanTitle: string = normalizeBgmTitle(title);
  const cleanArtist: string = artist.trim();
  if (cleanTitle === '') {
    return cleanArtist;
  }
  if (cleanArtist === '') {
    return cleanTitle;
  }
  const commaIdx: number = cleanArtist.indexOf(',');
  const slashIdx: number = cleanArtist.indexOf('/');
  let cutIdx: number = -1;
  if (commaIdx > 0 && slashIdx > 0) {
    cutIdx = Math.min(commaIdx, slashIdx);
  } else if (commaIdx > 0) {
    cutIdx = commaIdx;
  } else if (slashIdx > 0) {
    cutIdx = slashIdx;
  }
  const leadArtist: string = cutIdx > 0 ? cleanArtist.substring(0, cutIdx).trim() : cleanArtist;
  if (leadArtist === '' || cleanTitle.toLowerCase().indexOf(leadArtist.toLowerCase()) >= 0) {
    return cleanTitle;
  }
  return cleanTitle + ' ' + leadArtist;
}

/** 构造「复制歌名」剪贴板文本 */
export function formatBgmCopyText(title: string, artist: string): string {
  const cleanTitle: string = normalizeBgmTitle(title);
  const cleanArtist: string = artist.trim();
  if (cleanTitle === '') {
    return cleanArtist;
  }
  if (cleanArtist === '') {
    return cleanTitle;
  }
  return cleanTitle + ' - ' + cleanArtist;
}

/** 按指定 musicId 定位初始选中的曲目索引，未命中时回退第 0 首 */
export function resolveBgmInitialTrackIndex(tracks: VideoBgmTrack[], targetMusicId: string): number {
  if (tracks.length === 0) {
    return 0;
  }
  const target: string = targetMusicId.trim().toLowerCase();
  if (target === '') {
    return 0;
  }
  for (let i = 0; i < tracks.length; i++) {
    if (tracks[i].musicId.trim().toLowerCase() === target) {
      return i;
    }
  }
  return 0;
}
