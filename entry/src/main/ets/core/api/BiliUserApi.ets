import { fileIo } from '@kit.CoreFileKit';
import { AiContentLabel, ContentNoticeInfo } from '../../common/AiContentLabel';
import { ParsedBiliLink, parseBiliLink } from '../../common/BiliLinkParser';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  CommentJumpLink,
  DynamicFeedItem,
  DynamicLiveUpItem,
  DynamicQaJumpInfo,
  DynamicReserveInfo,
  DynamicUpItem,
  FansMedalItem,
  FavFolderItem,
  FollowGroupItem,
  LiveDanmakuMsg,
  MessageFeedItem,
  MessageFeedPageResult,
  MessageUnreadCounts,
  RelationUserItem,
  UploadedDynPic,
  VideoCardItem,
  WhisperCardPayload,
  WhisperMessageItem,
  WhisperSessionItem
} from '../../common/Types';
import { BILI_API_BASE, BILI_LIVE_BASE, BILI_VC_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { avToBv, md5Hex } from '../net/Md5';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';
import { BiliEmoteApi } from './BiliEmoteApi';

const BILI_APP_KEY: string = '1d8b6e7d45233436';
const BILI_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';
const BILI_APP_UA: string = 'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com)';
const DYN_FEED_FEATURES: string =
  'itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote,decorationCard,onlyfansAssetsV2,' +
  'forwardListHidden,ugcDelete,onlyfansQaCard,commentsNewVersion,avatarAutoTheme,' +
  'sunflowerStyle,cardsEnhance,eva3CardOpus,eva3CardVideo,eva3CardComment,eva3CardVote,eva3CardUser';

function signBiliAppParams(params: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = BILI_APP_KEY;
  out['build'] = '8430300';
  out['mobi_app'] = 'android';
  out['platform'] = 'android';
  out['ts'] = String(Math.floor(Date.now() / 1000));
  const sorted: string[] = Object.keys(out).sort();
  const parts: string[] = [];
  for (let i = 0; i < sorted.length; i++) {
    const k: string = sorted[i];
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
  }
  out['sign'] = md5Hex(parts.join('&') + BILI_APP_SEC);
  return out;
}

export interface WhisperSessionsResult {
  ok: boolean;
  items: WhisperSessionItem[];
}

export interface WhisperMessagesFetchResult {
  items: WhisperMessageItem[];
  maxSeqno: string;
}

interface ClearedUnreadEntry {
  clearedAtMs: number;
  clearedCount: number;
}

interface ClearedWhisperEntry {
  clearedAtMs: number;
  ackSeqno: string;
}

export interface DynamicFeedPage {
  items: DynamicFeedItem[];
  offset: string;
  hasMore: boolean;
  error: string;
}

export interface DynamicReserveClickResult {
  ok: boolean;
  finalBtnStatus: number;
  reserveUpdate: number;
  descUpdate: string;
  toast: string;
  message: string;
}

export interface HistoryPageResult {
  items: VideoCardItem[];
  nextMax: number;
  nextViewAt: number;
  nextBusiness: string;
  hasMore: boolean;
  ok?: boolean;
}

export interface MessageUnreadBreakdown {
  reply: number;
  at: number;
  like: number;
  sysMsg: number;
  whisper: number;
  total: number;
  feedOk: boolean;
  whisperOk: boolean;
}

export interface MessageFeedFetchResult {
  ok: boolean;
  items: MessageFeedItem[];
  lastViewAt: number;
  latestCount: number;
}

export interface UnreadWhisperTarget {
  talkerId: number;
  sessionType: number;
  unreadCount: number;
  maxSeqno: string;
}

export interface LiveRoomBrief {
  roomId: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  areaName: string;
  liveStatus: number;
  shortId?: number;
  online?: number;
}

export interface LiveRoomsStatusBatchResult {
  byRoomId: Map<number, LiveRoomBrief>;
  byUid: Map<number, LiveRoomBrief>;
}

export interface FavFolderPageResult {
  items: VideoCardItem[];
  hasMore: boolean;
  totalCount: number;
}

export interface BangumiFollowPageResult {
  items: VideoCardItem[];
  total: number;
  page: number;
  pageSize: number;
  hasMore: boolean;
  ok: boolean;
}

interface FavCreatedFolderMeta {
  cover: string;
  intro: string;
}

export interface DynamicPortalResult {
  ups: DynamicUpItem[];
  liveUps: DynamicLiveUpItem[];
  upHasMore?: boolean;
  upOffset?: string;
}

export interface DynamicUpListMoreResult {
  ups: DynamicUpItem[];
  hasMore: boolean;
  offset: string;
}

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
  liveStatus?: number;
  liveRoomId?: number;
  liveTitle?: string;
  liveCover?: string;
}

export interface UpVideosPage {
  items: VideoCardItem[];
  hasMore: boolean;
  totalCount: number;
  lastAid: number;
  ok: boolean;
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
}

export interface FavFoldersResult {
  ok: boolean;
  folders: FavFolderItem[];
  message: string;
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

interface RawDynPageResult {
  items: DynamicFeedItem[];
  rawCount: number;
  offset: string;
  hasMore: boolean;
  error: string;
  noData: boolean;
}

function hasRawDynamicItems(res: HttpJsonResult): boolean {
  if (!res.ok || res.raw === null) {
    return false;
  }
  const data: Record<string, Object> | null = asObj(res.raw['data']);
  if (data === null) {
    return false;
  }
  const rawItems = data['items'];
  return Array.isArray(rawItems) && (rawItems as Object[]).length > 0;
}

function parseReserveAdditional(
  additional: Record<string, Object> | null,
  dynId: string
): DynamicReserveInfo | undefined {
  if (additional === null) {
    return undefined;
  }
  const addType: string = asStr(additional['type']);
  const resObj: Record<string, Object> | null = asObj(additional['reserve']);
  if ((addType === 'ADDITIONAL_TYPE_RESERVE' || resObj !== null) && resObj !== null) {
    const state: number = asNum(resObj['state'], 0);
    if (state === -1) {
      return undefined;
    }
    const title: string = asStr(resObj['title']).trim();
    const desc1Obj: Record<string, Object> | null = asObj(resObj['desc1']);
    const desc2Obj: Record<string, Object> | null = asObj(resObj['desc2']);
    const desc3Obj: Record<string, Object> | null = asObj(resObj['desc3']);
    const desc1: string = desc1Obj !== null ? asStr(desc1Obj['text']).trim() : '';
    const desc1Style: number = desc1Obj !== null ? asNum(desc1Obj['style'], 0) : 0;
    const desc2: string = desc2Obj !== null ? asStr(desc2Obj['text']).trim() : '';
    const desc2Visible: boolean = desc2Obj !== null ? (desc2Obj['visible'] !== false) : false;
    const desc3: string = desc3Obj !== null ? asStr(desc3Obj['text']).trim() : '';
    const desc3JumpUrl: string = desc3Obj !== null ? asStr(desc3Obj['jump_url']).trim() : '';
    if (title === '' && desc1 === '' && desc3 === '') {
      return undefined;
    }
    const jumpUrl: string = asStr(resObj['jump_url']).trim();
    const btnObj: Record<string, Object> | null = asObj(resObj['button']);
    const checkObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['check']) : null;
    const uncheckObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['uncheck']) : null;
    const jumpStyleObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['jump_style']) : null;
    const btnType: number = btnObj !== null ? asNum(btnObj['type'], 2) : 0;
    const btnStatus: number = btnObj !== null ? asNum(btnObj['status'], 1) : 0;
    const checkTextRaw: string = checkObj !== null ? asStr(checkObj['text']).trim() : '';
    const uncheckTextRaw: string = uncheckObj !== null ? asStr(uncheckObj['text']).trim() : '';
    const rawBtnJumpUrl: string = btnObj !== null ? asStr(btnObj['jump_url']).trim() : '';
    const btnJumpUrl: string = rawBtnJumpUrl !== '' ? rawBtnJumpUrl : (btnType === 1 ? jumpUrl : '');
    return {
      rid: asNum(resObj['rid'], 0),
      title: title,
      desc1: desc1,
      desc1Style: desc1Style,
      desc2: desc2,
      desc2Visible: desc2Visible,
      desc3: desc3,
      desc3JumpUrl: desc3JumpUrl,
      reserveTotal: Math.max(0, asNum(resObj['reserve_total'], 0)),
      state: state,
      stype: asNum(resObj['stype'], 0),
      upMid: asNum(resObj['up_mid'], 0),
      jumpUrl: jumpUrl,
      hasButton: btnObj !== null,
      btnType: btnType,
      btnStatus: btnStatus,
      btnCheckText: checkTextRaw !== '' ? checkTextRaw : '已预约',
      btnUncheckText: uncheckTextRaw !== '' ? uncheckTextRaw : '预约',
      btnToast: uncheckObj !== null ? asStr(uncheckObj['toast']).trim() : '',
      btnDisable: uncheckObj !== null && asNum(uncheckObj['disable'], 0) === 1,
      btnJumpText: jumpStyleObj !== null ? asStr(jumpStyleObj['text']).trim() : '',
      btnJumpUrl: btnJumpUrl,
      dynId: dynId,
      fetchedAt: Date.now()
    };
  }

  const lotObj: Record<string, Object> | null = asObj(additional['upower_lottery']);
  if ((addType === 'ADDITIONAL_TYPE_UPOWER_LOTTERY' || lotObj !== null) && lotObj !== null) {
    const title: string = asStr(lotObj['title']).trim();
    const hintObj: Record<string, Object> | null = asObj(lotObj['hint']);
    const descObj: Record<string, Object> | null = asObj(lotObj['desc']);
    const desc1: string = hintObj !== null ? asStr(hintObj['text']).trim() : '';
    const desc3: string = descObj !== null ? asStr(descObj['text']).trim() : '';
    const desc3JumpUrl: string = descObj !== null ? asStr(descObj['jump_url']).trim() : '';
    const jumpUrl: string = asStr(lotObj['jump_url']).trim();
    if (title === '' && desc3 === '') {
      return undefined;
    }
    const btnObj: Record<string, Object> | null = asObj(lotObj['button']);
    const jumpStyleObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['jump_style']) : null;
    const checkObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['check']) : null;
    const btnJumpTextRaw: string = jumpStyleObj !== null ? asStr(jumpStyleObj['text']).trim() : '';
    const btnCheckTextRaw: string = checkObj !== null ? asStr(checkObj['text']).trim() : '';
    const rawBtnJumpUrl: string = btnObj !== null ? asStr(btnObj['jump_url']).trim() : '';
    const finalJumpUrl: string = rawBtnJumpUrl !== '' ? rawBtnJumpUrl : jumpUrl;
    return {
      rid: 0,
      title: title,
      desc1: desc1,
      desc1Style: 0,
      desc2: '',
      desc2Visible: false,
      desc3: desc3,
      desc3JumpUrl: desc3JumpUrl,
      reserveTotal: 0,
      state: asNum(lotObj['state'], 0),
      stype: 0,
      upMid: asNum(lotObj['up_mid'], 0),
      jumpUrl: jumpUrl,
      hasButton: btnObj !== null || finalJumpUrl !== '',
      btnType: 1,
      btnStatus: 1,
      btnCheckText: btnCheckTextRaw !== '' ? btnCheckTextRaw : '去参与',
      btnUncheckText: btnJumpTextRaw !== '' ? btnJumpTextRaw : (btnCheckTextRaw !== '' ? btnCheckTextRaw : '去参与'),
      btnToast: '',
      btnDisable: false,
      btnJumpText: btnJumpTextRaw !== '' ? btnJumpTextRaw : (btnCheckTextRaw !== '' ? btnCheckTextRaw : '去参与'),
      btnJumpUrl: finalJumpUrl,
      dynId: dynId,
      fetchedAt: Date.now()
    };
  }
  return undefined;
}

function normalizeDynJumpUrl(raw: string): string {
  let s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.startsWith('//')) {
    s = 'https:' + s;
  } else if (/^http:\/\//i.test(s)) {
    s = 'https://' + s.substring(7);
  }
  return s;
}

function buildQaJumpFromUrl(
  rawUrl: string,
  titleHint: string,
  subtitleHint: string,
  fallbackMid: number
): DynamicQaJumpInfo | undefined {
  const norm: string = normalizeDynJumpUrl(rawUrl);
  if (norm === '') {
    return undefined;
  }
  const parsed: ParsedBiliLink | null = parseBiliLink(norm);
  if (parsed === null || parsed.kind !== 'upower_qa') {
    return undefined;
  }
  const finalUrl: string = (parsed.webUrl !== undefined && parsed.webUrl !== '') ? parsed.webUrl : norm;
  const cleanTitle: string = titleHint.trim();
  const useDefaultTitle: boolean = cleanTitle === '' || cleanTitle === '网页链接' || /^https?:\/\//i.test(cleanTitle);
  const title: string = useDefaultTitle
    ? ((parsed.qaId !== undefined && parsed.qaId !== '') ? '充电专属问答详情' : '充电专属问答')
    : cleanTitle;
  const midVal: number = parsed.mid > 0 ? parsed.mid : (fallbackMid > 0 ? fallbackMid : 0);
  return {
    url: finalUrl,
    title: title,
    subtitle: subtitleHint.trim() !== '' ? subtitleHint.trim() : undefined,
    mid: midVal > 0 ? midVal : undefined,
    qaId: (parsed.qaId !== undefined && parsed.qaId !== '') ? parsed.qaId : undefined
  };
}

function extractRichTextJumpLinks(rawNodes: Object | undefined, out: CommentJumpLink[]): void {
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return;
  }
  for (let i = 0; i < rawNodes.length; i++) {
    const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
    if (node === null) {
      continue;
    }
    const rawJump: string = normalizeDynJumpUrl(asStr(node['jump_url']));
    if (rawJump === '') {
      continue;
    }
    const parsed: ParsedBiliLink | null = parseBiliLink(rawJump);
    if (parsed === null) {
      continue;
    }
    const origText: string = asStr(node['orig_text']).trim();
    const nodeText: string = asStr(node['text']).trim();
    const key: string = origText !== '' ? origText : nodeText;
    if (key === '') {
      continue;
    }
    let dup: boolean = false;
    for (let j = 0; j < out.length; j++) {
      if (out[j].key === key) {
        dup = true;
        break;
      }
    }
    if (dup) {
      continue;
    }
    const isGenericLabel: boolean = nodeText === '' || nodeText === '网页链接' || /^https?:\/\//i.test(nodeText);
    let title: string = nodeText !== '' ? nodeText : key;
    if (parsed.kind === 'upower_qa' && isGenericLabel) {
      title = (parsed.qaId !== undefined && parsed.qaId !== '') ? '充电专属问答详情' : '充电专属问答';
    } else if (parsed.kind === 'upower' && isGenericLabel) {
      title = '充电专属';
    }
    out.push({
      key: key,
      title: title,
      url: (parsed.webUrl !== undefined && parsed.webUrl !== '') ? parsed.webUrl : rawJump,
      kind: parsed.kind
    });
  }
}

function extractUpowerQaFromCardObj(
  obj: Record<string, Object> | null,
  authorMid: number
): DynamicQaJumpInfo | undefined {
  if (obj === null) {
    return undefined;
  }
  const btnObj: Record<string, Object> | null = asObj(obj['button']);
  const checkObj: Record<string, Object> | null = btnObj !== null ? asObj(btnObj['check']) : null;
  const titleHint: string = asStr(obj['title']).trim() !== ''
    ? asStr(obj['title']).trim()
    : asStr(obj['head_text']).trim();
  const subHint: string = asStr(obj['desc1']).trim() !== ''
    ? asStr(obj['desc1']).trim()
    : (asStr(obj['desc']).trim() !== '' ? asStr(obj['desc']).trim() : asStr(obj['hint_message']).trim());
  const urlCandidates: string[] = [
    asStr(obj['jump_url']),
    asStr(obj['url']),
    btnObj !== null ? asStr(btnObj['jump_url']) : '',
    checkObj !== null ? asStr(checkObj['jump_url']) : ''
  ];
  for (let i = 0; i < urlCandidates.length; i++) {
    const hit: DynamicQaJumpInfo | undefined = buildQaJumpFromUrl(urlCandidates[i], titleHint, subHint, authorMid);
    if (hit !== undefined) {
      return hit;
    }
  }
  const rawQaId: string = asStr(obj['qa_id']).trim();
  if (/^\d+$/.test(rawQaId) && Number(rawQaId) > 0) {
    return {
      url: 'https://www.bilibili.com/h5/upower/qa-detail?qa_id=' + rawQaId + '&navhide=1&prePage=dynamic',
      title: titleHint !== '' ? titleHint : '充电专属问答详情',
      subtitle: subHint !== '' ? subHint : undefined,
      mid: authorMid > 0 ? authorMid : undefined,
      qaId: rawQaId
    };
  }
  return undefined;
}

function extractUpowerQaFromText(text: string, authorMid: number): DynamicQaJumpInfo | undefined {
  if (text === '') {
    return undefined;
  }
  const urlRe: RegExp = /(?:https?:\/\/)?(?:(?:www|m|member)\.)?bilibili\.com\/(?:(?:h5\/upower|charge\/h5)\/qa-[a-z-]+|mall\/upower-manage\/qa\/(?:list|detail))[^\s\u4e00-\u9fff<>'"`()[\]{}，。！？；：、（）【】《》]*/i;
  const m: RegExpMatchArray | null = text.match(urlRe);
  if (m !== null && m.length > 0) {
    return buildQaJumpFromUrl(m[0], '', '', authorMid);
  }
  return undefined;
}

function parseDynamicItem(raw: Record<string, Object>, depth: number = 0): DynamicFeedItem | null {
  const idStr: string = asStr(raw['id_str']);
  const id: string = idStr !== '' ? idStr : asStr(raw['id']);
  if (id === '' && depth === 0) {
    return null;
  }
  const modules: Record<string, Object> | null = asObj(raw['modules']);
  if (modules === null) {
    return null;
  }
  const author: Record<string, Object> | null = asObj(modules['module_author']);
  const dyn: Record<string, Object> | null = asObj(modules['module_dynamic']);
  const stat: Record<string, Object> | null = asObj(modules['module_stat']);
  const basic: Record<string, Object> | null = asObj(raw['basic']);

  let text: string = '';
  const images: string[] = [];
  const jumpLinks: CommentJumpLink[] = [];
  let upowerQa: DynamicQaJumpInfo | undefined = undefined;
  const rawType: string = asStr(raw['type']);
  const authorType: string = author !== null ? asStr(author['type']) : '';
  const authorJumpUrl: string = author !== null ? asStr(author['jump_url']) : '';
  const basicJumpUrl: string = basic !== null ? asStr(basic['jump_url']) : '';
  const authorMidRaw: number = author !== null ? asNum(author['mid']) : 0;
  const authorNameVal: string = author !== null ? asStr(author['name']) : '';
  const authorFaceVal: string = author !== null ? Format.imgUrl(asStr(author['face']), 120) : '';
  const isPgcDynType: boolean = rawType === 'DYNAMIC_TYPE_PGC' || rawType === 'DYNAMIC_TYPE_PGC_UNION';
  const isAuthorSpaceUrl: boolean = authorJumpUrl.indexOf('space.bilibili.com') >= 0;
  const isPgcAuthor: boolean = authorType === 'AUTHOR_TYPE_PGC' ||
    (isPgcDynType && authorType !== 'AUTHOR_TYPE_NORMAL' && !isAuthorSpaceUrl);
  const authorMidVal: number = isPgcAuthor ? 0 : authorMidRaw;
  const pubActionVal: string = author !== null ? asStr(author['pub_action']) : '';
  let videoBvid: string = '';
  let videoAid: number = 0;
  let videoTitle: string = '';
  let videoCover: string = '';
  let videoDurText: string = '';
  let videoPlayText: string = '';
  let videoDanmakuText: string = '';
  let liveRoomId: number = 0;
  let liveTitle: string = '';
  let liveCover: string = '';
  let liveArea: string = '';
  let liveStatus: number = 0;
  let pgcSeasonId: number = 0;
  let pgcEpId: number = 0;
  let pgcTitle: string = '';
  let pgcCover: string = '';
  let pgcBadge: string = '';
  let pgcJumpUrl: string = '';
  let hasRawPgcMajor: boolean = false;

  if (dyn !== null) {
    const desc: Record<string, Object> | null = asObj(dyn['desc']);
    if (desc !== null) {
      text = asStr(desc['text']);
      BiliEmoteApi.registerFromRichNodes(desc['rich_text_nodes']);
      extractRichTextJumpLinks(desc['rich_text_nodes'], jumpLinks);
    }
    const major: Record<string, Object> | null = asObj(dyn['major']);
    if (major !== null) {
      const archive: Record<string, Object> | null = asObj(major['archive']);
      if (archive !== null) {
        videoBvid = asStr(archive['bvid']);
        videoAid = asNum(archive['aid']);
        videoTitle = asStr(archive['title']);
        videoCover = Format.imgUrl(asStr(archive['cover']), 720);
        videoDurText = asStr(archive['duration_text']);
        const aStat: Record<string, Object> | null = asObj(archive['stat']);
        if (aStat !== null) {
          videoPlayText = asStr(aStat['play']);
          videoDanmakuText = asStr(aStat['danmaku']);
        }
      }
      const ugcSeason: Record<string, Object> | null = asObj(major['ugc_season']);
      if (videoBvid === '' && ugcSeason !== null) {
        videoBvid = asStr(ugcSeason['bvid']);
        videoAid = asNum(ugcSeason['aid']);
        videoTitle = asStr(ugcSeason['title']);
        videoCover = Format.imgUrl(asStr(ugcSeason['cover']), 720);
        videoDurText = asStr(ugcSeason['duration_text']);
        const uStat: Record<string, Object> | null = asObj(ugcSeason['stat']);
        if (uStat !== null) {
          videoPlayText = asStr(uStat['play']);
          videoDanmakuText = asStr(uStat['danmaku']);
        }
      }
      const liveRcmd: Record<string, Object> | null = asObj(major['live_rcmd']);
      if (liveRcmd !== null) {
        let playInfo: Record<string, Object> | null = asObj(liveRcmd['live_play_info']);
        if (playInfo === null) {
          const rawContent: string = asStr(liveRcmd['content']);
          if (rawContent !== '') {
            try {
              const parsedContent: Record<string, Object> = JSON.parse(rawContent) as Record<string, Object>;
              playInfo = asObj(parsedContent['live_play_info']);
            } catch (_e) {
            }
          }
        }
        if (playInfo !== null) {
          liveRoomId = asNum(playInfo['room_id']);
          liveTitle = asStr(playInfo['title']);
          liveCover = Format.imgUrl(asStr(playInfo['cover']), 720);
          liveArea = asStr(playInfo['area_name']);
          liveStatus = asNum(playInfo['live_status'], 1);
        }
      }
      const liveObj: Record<string, Object> | null = asObj(major['live']);
      if (liveRoomId <= 0 && liveObj !== null) {
        liveRoomId = asNum(liveObj['id']);
        liveTitle = asStr(liveObj['title']);
        liveCover = Format.imgUrl(asStr(liveObj['cover']), 720);
        liveArea = asStr(liveObj['desc_first']);
        liveStatus = asNum(liveObj['live_state'], 1);
      }
      const draw: Record<string, Object> | null = asObj(major['draw']);
      if (draw !== null) {
        const items = draw['items'];
        if (Array.isArray(items)) {
          for (let i = 0; i < items.length && images.length < 9; i++) {
            const p: Record<string, Object> | null = asObj(items[i] as Object);
            if (p !== null) {
              const rawSrc: string = asStr(p['src']) !== '' ? asStr(p['src']) : asStr(p['url']);
              const src: string = Format.imgUrl(rawSrc, 640);
              if (src !== '' && images.indexOf(src) < 0) {
                images.push(src);
              }
            }
          }
        }
      }
      const opus: Record<string, Object> | null = asObj(major['opus']);
      if (opus !== null) {
        const summary: Record<string, Object> | null = asObj(opus['summary']);
        if (summary !== null) {
          BiliEmoteApi.registerFromRichNodes(summary['rich_text_nodes']);
          extractRichTextJumpLinks(summary['rich_text_nodes'], jumpLinks);
          if (text === '') {
            text = asStr(summary['text']);
          }
        }
        const opusTitle: string = asStr(opus['title']);
        if (opusTitle !== '') {
          text = text !== '' ? (opusTitle + '\n' + text) : opusTitle;
        }
        const pics = opus['pics'];
        if (Array.isArray(pics)) {
          for (let i = 0; i < pics.length && images.length < 9; i++) {
            const p: Record<string, Object> | null = asObj(pics[i] as Object);
            if (p !== null) {
              const rawUrl: string = asStr(p['url']) !== '' ? asStr(p['url']) : asStr(p['src']);
              const src: string = Format.imgUrl(rawUrl, 640);
              if (src !== '' && images.indexOf(src) < 0) {
                images.push(src);
              }
            }
          }
        }
      }
      const articleObj: Record<string, Object> | null = asObj(major['article']);
      if (articleObj !== null && opus === null) {
        const artTitle: string = asStr(articleObj['title']);
        const artDesc: string = asStr(articleObj['desc']);
        if (artTitle !== '' || artDesc !== '') {
          const combined: string = artTitle !== '' && artDesc !== ''
            ? (artTitle + '\n' + artDesc)
            : (artTitle !== '' ? artTitle : artDesc);
          text = text !== '' ? (text + '\n' + combined) : combined;
        }
        const covers = articleObj['covers'];
        if (Array.isArray(covers)) {
          for (let i = 0; i < covers.length && images.length < 9; i++) {
            const src: string = Format.imgUrl(asStr(covers[i] as Object), 640);
            if (src !== '') {
              images.push(src);
            }
          }
        }
      }
      const pgcObj: Record<string, Object> | null = asObj(major['pgc']);
      if (pgcObj !== null) {
        hasRawPgcMajor = true;
        pgcEpId = asNum(pgcObj['epid']) > 0 ? asNum(pgcObj['epid']) : asNum(pgcObj['ep_id']);
        pgcSeasonId = asNum(pgcObj['season_id']);
        pgcTitle = asStr(pgcObj['title']);
        pgcCover = Format.imgUrl(asStr(pgcObj['cover']), 720);
        pgcJumpUrl = asStr(pgcObj['jump_url']);
        const pgcBadgeObj: Record<string, Object> | null = asObj(pgcObj['badge']);
        pgcBadge = pgcBadgeObj !== null ? asStr(pgcBadgeObj['text']).trim() : '';
        if (pgcBadge === '') {
          const subType: number = asNum(pgcObj['sub_type'], 0);
          if (subType === 1) {
            pgcBadge = '番剧';
          } else if (subType === 2) {
            pgcBadge = '电影';
          } else if (subType === 3) {
            pgcBadge = '纪录片';
          } else if (subType === 4) {
            pgcBadge = '国创';
          } else if (subType === 5) {
            pgcBadge = '电视剧';
          } else if (subType === 7) {
            pgcBadge = '综艺';
          } else {
            pgcBadge = '追剧';
          }
        }
        const pgcStat: Record<string, Object> | null = asObj(pgcObj['stat']);
        if (pgcStat !== null) {
          if (videoPlayText === '') {
            videoPlayText = asStr(pgcStat['play']);
          }
          if (videoDanmakuText === '') {
            videoDanmakuText = asStr(pgcStat['danmaku']);
          }
        }
      }
      const commonObj: Record<string, Object> | null = asObj(major['common']);
      if (commonObj !== null) {
        const cJump: string = asStr(commonObj['jump_url']);
        const cParsed: ParsedBiliLink | null = cJump !== '' ? parseBiliLink(cJump) : null;
        if (pgcEpId <= 0 && pgcSeasonId <= 0 && cParsed !== null && cParsed.kind === 'bangumi' &&
          (cParsed.epId > 0 || cParsed.seasonId > 0)) {
          pgcEpId = cParsed.epId;
          pgcSeasonId = cParsed.seasonId;
          pgcTitle = asStr(commonObj['title']);
          pgcCover = Format.imgUrl(asStr(commonObj['cover']), 720);
          pgcJumpUrl = cJump;
          const cBadgeObj: Record<string, Object> | null = asObj(commonObj['badge']);
          pgcBadge = cBadgeObj !== null && asStr(cBadgeObj['text']).trim() !== ''
            ? asStr(cBadgeObj['text']).trim()
            : '追剧';
        } else {
          const cTitle: string = asStr(commonObj['title']);
          const cDesc: string = asStr(commonObj['desc']);
          if (text === '' && (cTitle !== '' || cDesc !== '')) {
            text = cTitle !== '' && cDesc !== '' ? (cTitle + '\n' + cDesc) : (cTitle !== '' ? cTitle : cDesc);
          }
          const cCover: string = Format.imgUrl(asStr(commonObj['cover']), 640);
          if (cCover !== '' && images.length === 0) {
            images.push(cCover);
          }
        }
      }
      const noneObj: Record<string, Object> | null = asObj(major['none']);
      if (noneObj !== null && text === '') {
        text = asStr(noneObj['tips']);
      }
    }
  }

  let isGoods: boolean = false;
  let isChargeOnly: boolean = false;
  let isAigc: boolean = basic !== null && (basic['aigc'] === true || asNum(basic['aigc']) === 1);
  const disputeObj: Record<string, Object> | null = asObj(modules['module_dispute']);
  const dynNotice: ContentNoticeInfo = AiContentLabel.extractFromDynamicDispute(disputeObj, isAigc);
  let contentNotice: string = dynNotice.msg;
  let contentNoticeLink: string = dynNotice.link;
  if (!isAigc && AiContentLabel.isAiNotice(contentNotice)) {
    isAigc = true;
  }
  if (videoBvid !== '' && contentNotice === '') {
    const cachedArcNotice: ContentNoticeInfo | null = AiContentLabel.getCachedVideoNotice(videoBvid);
    if (cachedArcNotice !== null && AiContentLabel.isAiNotice(cachedArcNotice.msg)) {
      contentNotice = cachedArcNotice.msg;
      contentNoticeLink = cachedArcNotice.link;
      isAigc = true;
    }
  }
  let reserveInfo: DynamicReserveInfo | undefined = undefined;
  const modTag: Record<string, Object> | null = asObj(modules['module_tag']);
  if (modTag !== null && asStr(modTag['text']).indexOf('充电专属') >= 0) {
    isChargeOnly = true;
  }
  if (asObj(modules['module_blocked']) !== null) {
    isChargeOnly = true;
  }
  if (basic !== null && basic['is_only_fans'] === true) {
    isChargeOnly = true;
  }
  if (dyn !== null) {
    const additional: Record<string, Object> | null = asObj(dyn['additional']);
    if (additional !== null) {
      const addType: string = asStr(additional['type']);
      // B 站接口对未命中的 union 字段会显式返回 null，不能用 !== undefined 误判
      if (addType === 'ADDITIONAL_TYPE_GOODS' || asObj(additional['goods']) !== null) {
        isGoods = true;
      }
      reserveInfo = parseReserveAdditional(additional, id);
      if (upowerQa === undefined) {
        upowerQa = extractUpowerQaFromCardObj(asObj(additional['qa']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(additional['upower_qa']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(additional['upower_common']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(additional['common']), authorMidVal);
      }
    }
    const major: Record<string, Object> | null = asObj(dyn['major']);
    if (major !== null) {
      const majorType: string = asStr(major['type']);
      if (
        majorType === 'MAJOR_TYPE_BLOCKED' ||
        majorType.indexOf('UPOWER') >= 0 ||
        asObj(major['blocked']) !== null
      ) {
        isChargeOnly = true;
      }
      if (upowerQa === undefined) {
        upowerQa = extractUpowerQaFromCardObj(asObj(major['qa']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(major['upower_qa']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(major['upower_common']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(major['blocked']), authorMidVal) ??
          extractUpowerQaFromCardObj(asObj(major['common']), authorMidVal);
      }
      const arc: Record<string, Object> | null = asObj(major['archive']);
      if (arc !== null) {
        const bdg: Record<string, Object> | null = asObj(arc['badge']);
        if (
          (bdg !== null && ChargeContentLabel.isChargeBadgeText(asStr(bdg['text']))) ||
          ChargeContentLabel.detectFromRaw(arc)
        ) {
          isChargeOnly = true;
        }
      }
    }
  }

  let origAuthor: string = '';
  let origText: string = '';
  let origVideoBvid: string = '';
  let origVideoTitle: string = '';
  let origVideoCover: string = '';
  let origReserve: DynamicReserveInfo | undefined = undefined;
  let origItem: DynamicFeedItem | undefined = undefined;
  const origRaw: Record<string, Object> | null = depth < 1 ? asObj(raw['orig']) : null;
  if (origRaw !== null) {
    const parsedOrig: DynamicFeedItem | null = parseDynamicItem(origRaw, depth + 1);
    if (parsedOrig !== null) {
      origAuthor = parsedOrig.authorName;
      origText = parsedOrig.text;
      origVideoBvid = parsedOrig.videoBvid;
      origVideoTitle = parsedOrig.videoTitle;
      origVideoCover = parsedOrig.videoCover;
      origReserve = parsedOrig.reserve;
      origItem = parsedOrig;
      if (parsedOrig.isGoods === true) {
        isGoods = true;
      }
      if (parsedOrig.isChargeOnly === true) {
        isChargeOnly = true;
      }
      if (parsedOrig.isAigc === true) {
        isAigc = true;
      }
      if (contentNotice === '' && parsedOrig.contentNotice !== undefined && parsedOrig.contentNotice !== '') {
        contentNotice = parsedOrig.contentNotice;
        contentNoticeLink = parsedOrig.contentNoticeLink ?? '';
      }
    }
  }
  if (videoBvid !== '') {
    if (isChargeOnly) {
      ChargeContentLabel.rememberVideoCharge(videoBvid, true);
    } else if (ChargeContentLabel.getCachedVideoCharge(videoBvid)) {
      isChargeOnly = true;
    }
  }

  const likeObj: Record<string, Object> | null = stat !== null ? asObj(stat['like']) : null;
  const cmtObj: Record<string, Object> | null = stat !== null ? asObj(stat['comment']) : null;
  const fwdObj: Record<string, Object> | null = stat !== null ? asObj(stat['forward']) : null;

  if (upowerQa === undefined) {
    for (let i = 0; i < jumpLinks.length; i++) {
      if (jumpLinks[i].kind === 'upower_qa') {
        upowerQa = buildQaJumpFromUrl(jumpLinks[i].url, jumpLinks[i].title, '', authorMidVal);
        if (upowerQa !== undefined) {
          break;
        }
      }
    }
  }
  if (upowerQa === undefined) {
    upowerQa = extractUpowerQaFromText(text, authorMidVal);
  }
  if (upowerQa === undefined && isChargeOnly && authorMidVal > 0 &&
    (pubActionVal.indexOf('提问') >= 0 || pubActionVal.indexOf('问答') >= 0 || text.indexOf('充电专属问答') >= 0)) {
    upowerQa = {
      url: 'https://www.bilibili.com/h5/upower/qa-list?mid=' + String(authorMidVal) + '&navhide=1&prePage=dynamic',
      title: '充电专属问答',
      mid: authorMidVal
    };
  }

  // 补全 PGC 剧集 epId / seasonId（兼容 jump_url / module_author.jump_url / basic.jump_url 与 AUTHOR_TYPE_PGC 的 season_id）
  if (pgcEpId <= 0 || pgcSeasonId <= 0) {
    const pgcUrlCandidates: string[] = [pgcJumpUrl, authorJumpUrl, basicJumpUrl];
    for (let pi = 0; pi < pgcUrlCandidates.length; pi++) {
      const candidate: string = pgcUrlCandidates[pi];
      if (candidate === '') {
        continue;
      }
      const parsedPgc: ParsedBiliLink | null = parseBiliLink(candidate);
      if (parsedPgc !== null && parsedPgc.kind === 'bangumi') {
        if (pgcEpId <= 0 && parsedPgc.epId > 0) {
          pgcEpId = parsedPgc.epId;
        }
        if (pgcSeasonId <= 0 && parsedPgc.seasonId > 0) {
          pgcSeasonId = parsedPgc.seasonId;
        }
        if (pgcJumpUrl === '') {
          pgcJumpUrl = candidate;
        }
      }
    }
  }
  if (isPgcAuthor && pgcSeasonId <= 0 && authorMidRaw > 0) {
    pgcSeasonId = authorMidRaw;
  }
  const hasPgcCard: boolean = pgcEpId > 0 || pgcSeasonId > 0;
  if (hasPgcCard) {
    if (pgcTitle === '') {
      pgcTitle = text !== '' ? text : authorNameVal;
    }
    if (pgcCover === '' && authorFaceVal !== '') {
      pgcCover = authorFaceVal;
    }
    if (pgcBadge === '') {
      pgcBadge = '追剧';
    }
  } else if (hasRawPgcMajor) {
    if (pgcTitle !== '' && text === '') {
      text = pgcTitle;
    }
    if (pgcCover !== '' && images.length === 0) {
      images.push(pgcCover);
    }
  }

  return {
    id: id,
    type: rawType,
    authorMid: authorMidVal,
    authorName: authorNameVal,
    authorFace: authorFaceVal,
    pubTime: author !== null ? asStr(author['pub_time']) : '',
    pubAction: pubActionVal,
    text: text,
    images: images,
    videoBvid: videoBvid,
    videoAid: videoAid,
    videoTitle: videoTitle,
    videoCover: videoCover,
    videoDurationText: videoDurText,
    videoPlayText: videoPlayText,
    videoDanmakuText: videoDanmakuText,
    likeCount: likeObj !== null ? asNum(likeObj['count']) : 0,
    commentCount: cmtObj !== null ? asNum(cmtObj['count']) : 0,
    forwardCount: fwdObj !== null ? asNum(fwdObj['count']) : 0,
    isLiked: likeObj !== null && likeObj['status'] === true,
    commentOid: basic !== null ? asStr(basic['comment_id_str']) : '',
    commentType: basic !== null ? asNum(basic['comment_type'], 17) : 17,
    origAuthorName: origAuthor,
    origText: origText,
    origVideoBvid: origVideoBvid,
    origVideoTitle: origVideoTitle,
    origVideoCover: origVideoCover,
    isGoods: isGoods,
    isChargeOnly: isChargeOnly,
    liveRoomId: liveRoomId,
    liveTitle: liveTitle,
    liveCover: liveCover,
    liveArea: liveArea,
    liveStatus: liveStatus,
    reserve: reserveInfo,
    origReserve: origReserve,
    origItem: origItem,
    contentNotice: contentNotice !== '' ? contentNotice : undefined,
    contentNoticeLink: contentNoticeLink !== '' ? contentNoticeLink : undefined,
    isAigc: isAigc ? true : undefined,
    jumpLinks: jumpLinks.length > 0 ? jumpLinks : undefined,
    upowerQa: upowerQa,
    pgcSeasonId: hasPgcCard && pgcSeasonId > 0 ? pgcSeasonId : undefined,
    pgcEpId: hasPgcCard && pgcEpId > 0 ? pgcEpId : undefined,
    pgcTitle: hasPgcCard && pgcTitle !== '' ? pgcTitle : undefined,
    pgcCover: hasPgcCard && pgcCover !== '' ? pgcCover : undefined,
    pgcBadge: hasPgcCard && pgcBadge !== '' ? pgcBadge : undefined,
    pgcJumpUrl: hasPgcCard && pgcJumpUrl !== '' ? pgcJumpUrl : undefined,
    isPgcAuthor: isPgcAuthor ? true : undefined
  };
}

interface DynThumbPayload {
  dyn_id_str: string;
  up: number;
  spmid: string;
}

interface DynReserveClickPayload {
  reserve_id: number;
  cur_btn_status: number;
  dynamic_id_str: string;
  reserve_total: number;
}

interface DynContentPiece {
  raw_text: string;
  type: number;
  biz_id: string;
}

interface DynContentBox {
  contents: DynContentPiece[];
}

interface DynCreateInner {
  content: DynContentBox;
  scene: number;
}

interface DynCreatePayload {
  dyn_req: DynCreateInner;
}

interface DynRepostSrc {
  dyn_id_str: string;
}

interface DynRepostPayload {
  dyn_req: DynCreateInner;
  web_repost_src: DynRepostSrc;
}

interface DynAppMeta {
  from: string;
  mobi_app: string;
}

interface DynMetaWrap {
  app_meta: DynAppMeta;
}

interface DynVideoRepostInner {
  content: DynContentBox;
  scene: number;
  upload_id: string;
  meta: DynMetaWrap;
}

interface DynRepostRevsId {
  dyn_type: number;
  rid: number;
}

interface DynVideoRepostSrc {
  revs_id: DynRepostRevsId;
}

interface DynVideoRepostPayload {
  dyn_req: DynVideoRepostInner;
  web_repost_src: DynVideoRepostSrc;
}

export interface RepostVideoResult {
  ok: boolean;
  message: string;
  dynId: string;
}

interface DynRemovePayload {
  dyn_id_str: string;
}

/**
 * 动态流、关注 UP 列表、我的历史/稍后再看/收藏夹（含首个视频真实封面自动拉取）、追番、消息与 UP 主空间接口。
 */
interface ParsedWhisperContent {
  text: string;
  summary: string;
  card?: WhisperCardPayload;
}

function parseWhisperMessageContent(msgType: number, rawC: string): ParsedWhisperContent {
  const fallbackRaw: string = rawC.trim();
  if (msgType === 5) {
    return { text: '[已撤回消息]', summary: '[撤回了一条消息]' };
  }
  let parsed: Record<string, Object> | null = null;
  try {
    const obj: Object = JSON.parse(rawC) as Object;
    parsed = asObj(obj);
  } catch (_e) {
    parsed = null;
  }
  if (parsed === null) {
    return {
      text: fallbackRaw !== '' ? fallbackRaw : '[富媒体消息]',
      summary: fallbackRaw !== '' ? fallbackRaw : '[消息]'
    };
  }

  const pickStr = (keys: string[]): string => {
    for (let i = 0; i < keys.length; i++) {
      const v: string = asStr(parsed![keys[i]]).trim();
      if (v !== '') {
        return v;
      }
    }
    return '';
  };

  const pickNum = (keys: string[]): number => {
    for (let i = 0; i < keys.length; i++) {
      const v: number = asNum(parsed![keys[i]], 0);
      if (v > 0) {
        return Math.floor(v);
      }
    }
    return 0;
  };

  const extractBvidFromUrl = (rawUrl: string): string => {
    const m: RegExpMatchArray | null = rawUrl.match(/BV[0-9A-Za-z]{10}/);
    return m !== null ? m[0] : '';
  };

  const normalizeJumpUrl = (u: string): string => {
    const c: string = u.trim();
    if (c === '') {
      return '';
    }
    if (c.startsWith('//')) {
      return 'https:' + c;
    }
    return c;
  };

  // msg_type=1：纯文本
  if (msgType === 1) {
    const plain: string = pickStr(['content', 'text', 'title']);
    return {
      text: plain !== '' ? plain : '[消息]',
      summary: plain !== '' ? plain : '[消息]'
    };
  }

  // msg_type=2：图片消息
  if (msgType === 2) {
    const rawImg: string = pickStr(['url', 'pic_url', 'img_url', 'src', 'cover']);
    const fullImg: string = Format.imgUrl(rawImg, 0);
    const thumbImg: string = Format.imgUrl(rawImg, 640);
    const imgW: number = pickNum(['width', 'w']);
    const imgH: number = pickNum(['height', 'h']);
    if (thumbImg !== '') {
      const card: WhisperCardPayload = {
        kind: 'image',
        badge: '图片',
        title: '',
        subtitle: '',
        cover: thumbImg,
        rawImageUrl: fullImg !== '' ? fullImg : thumbImg,
        bvid: '',
        aid: 0,
        url: fullImg !== '' ? fullImg : thumbImg,
        author: '',
        imageWidth: imgW > 0 ? imgW : undefined,
        imageHeight: imgH > 0 ? imgH : undefined
      };
      return { text: '[图片消息]', summary: '[图片]', card: card };
    }
    return { text: '[图片消息]', summary: '[图片]' };
  }

  // msg_type=11：UP 主视频投稿推送
  if (msgType === 11) {
    const title: string = pickStr(['title', 'headline', 'content', 'text']);
    const attachMsg: string = pickStr(['attach_msg', 'desc', 'summary']);
    const rawCover: string = pickStr(['cover', 'thumb', 'pic', 'pic_url']);
    const cover: string = Format.imgUrl(rawCover, 640);
    const aid: number = pickNum(['rid', 'aid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    let bvid: string = pickStr(['bvid']);
    if (bvid === '' && rawUrl !== '') {
      bvid = extractBvidFromUrl(rawUrl);
    }
    if (bvid === '' && aid > 0) {
      bvid = avToBv(aid);
    }
    const durationSec: number = pickNum(['times', 'duration']);
    const viewCount: number = pickNum(['view', 'play', 'views']);
    const danmakuCount: number = pickNum(['danmaku', 'dm']);
    const author: string = pickStr(['author', 'uname', 'up_name', 'name']);
    const authorMid: number = pickNum(['author_id', 'up_mid', 'uid', 'mid']);
    const invalidFlag: boolean = parsed['is_invalid'] === true ||
      parsed['invalid'] === true ||
      asNum(parsed['state'], 0) < 0 ||
      title === '已失效视频' ||
      (bvid === '' && aid <= 0 && rawUrl === '');
    const resolvedUrl: string = rawUrl !== ''
      ? rawUrl
      : (bvid !== '' ? ('https://www.bilibili.com/video/' + bvid) : (aid > 0 ? ('https://www.bilibili.com/video/av' + String(aid)) : ''));
    const card: WhisperCardPayload = {
      kind: 'video_push',
      badge: '视频投稿',
      title: title !== '' ? title : (invalidFlag ? '已失效视频' : (bvid !== '' ? bvid : '视频投稿')),
      subtitle: attachMsg !== title ? attachMsg : '',
      cover: cover,
      bvid: bvid,
      aid: aid,
      url: resolvedUrl,
      author: author,
      authorMid: authorMid > 0 ? authorMid : undefined,
      durationSec: durationSec > 0 ? durationSec : undefined,
      viewCount: viewCount > 0 ? viewCount : undefined,
      danmakuCount: danmakuCount > 0 ? danmakuCount : undefined,
      invalid: invalidFlag ? true : undefined
    };
    const labelText: string = title !== '' ? title : '[视频投稿]';
    return {
      text: labelText,
      summary: '[视频投稿] ' + labelText,
      card: card
    };
  }

  // msg_type=7：分享卡片（视频 / 番剧 / 专栏 / 动态 / 直播等）
  if (msgType === 7) {
    const source: number = Math.floor(asNum(parsed['source'], 0));
    const idNum: number = pickNum(['id', 'rid', 'aid']);
    const title: string = pickStr(['title', 'headline', 'content', 'text']);
    const subtitle: string = pickStr(['desc', 'attach_msg', 'summary']);
    const rawCover: string = pickStr(['thumb', 'cover', 'pic', 'pic_url']);
    const cover: string = Format.imgUrl(rawCover, 640);
    const author: string = pickStr(['author', 'uname', 'name']);
    const authorMid: number = pickNum(['author_id', 'mid', 'uid']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    const durationSec: number = pickNum(['times', 'duration']);
    const viewCount: number = pickNum(['view', 'play']);
    const danmakuCount: number = pickNum(['danmaku']);
    let bvid: string = pickStr(['bvid']);
    if (bvid === '' && rawUrl !== '') {
      bvid = extractBvidFromUrl(rawUrl);
    }
    const isBangumiShare: boolean = source === 16 || rawUrl.indexOf('/bangumi/play/') >= 0;
    const isArticleShare: boolean = source === 6 || rawUrl.indexOf('/read/cv') >= 0;
    const isLiveShare: boolean = source === 14 || rawUrl.indexOf('live.bilibili.com') >= 0;
    const isDynamicShare: boolean = source === 11 || rawUrl.indexOf('/opus/') >= 0 || rawUrl.indexOf('t.bilibili.com') >= 0;
    const isVideoShare: boolean = !isBangumiShare && !isArticleShare && !isLiveShare && !isDynamicShare &&
      (source === 5 || bvid !== '' || (source === 0 && idNum > 0));
    if (isVideoShare && bvid === '' && idNum > 0) {
      bvid = avToBv(idNum);
    }

    let kind: string = 'share';
    let badge: string = '分享';
    let resolvedUrl: string = rawUrl;
    let epId: number = 0;
    let roomId: number = 0;
    let articleId: string = '';
    let dynamicId: string = '';
    if (isVideoShare) {
      kind = 'share';
      badge = '视频分享';
      if (resolvedUrl === '' && bvid !== '') {
        resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
      }
    } else if (isBangumiShare) {
      kind = 'share';
      badge = '番剧分享';
      epId = idNum;
      if (resolvedUrl === '' && epId > 0) {
        resolvedUrl = 'https://www.bilibili.com/bangumi/play/ep' + String(epId);
      }
    } else if (isArticleShare) {
      kind = 'article';
      badge = '专栏分享';
      articleId = idNum > 0 ? String(idNum) : '';
      if (resolvedUrl === '' && idNum > 0) {
        resolvedUrl = 'https://www.bilibili.com/read/cv' + String(idNum);
      }
    } else if (isLiveShare) {
      kind = 'live';
      badge = '直播分享';
      roomId = idNum;
      if (resolvedUrl === '' && roomId > 0) {
        resolvedUrl = 'https://live.bilibili.com/' + String(roomId);
      }
    } else if (isDynamicShare) {
      kind = 'notice';
      badge = '动态分享';
      dynamicId = idNum > 0 ? String(idNum) : '';
      if (resolvedUrl === '' && dynamicId !== '') {
        resolvedUrl = 'https://www.bilibili.com/opus/' + dynamicId;
      }
    }
    const invalidFlag: boolean = parsed['is_invalid'] === true ||
      parsed['invalid'] === true ||
      title === '已失效视频' ||
      (bvid === '' && epId <= 0 && roomId <= 0 && resolvedUrl === '' && idNum <= 0);
    const card: WhisperCardPayload = {
      kind: kind,
      badge: badge,
      title: title !== '' ? title : (invalidFlag ? '已失效内容' : badge),
      subtitle: subtitle !== title ? subtitle : '',
      cover: cover,
      bvid: bvid,
      aid: isVideoShare ? idNum : 0,
      epId: epId > 0 ? epId : undefined,
      roomId: roomId > 0 ? roomId : undefined,
      articleId: articleId !== '' ? articleId : undefined,
      dynamicId: dynamicId !== '' ? dynamicId : undefined,
      url: resolvedUrl,
      author: author,
      authorMid: authorMid > 0 ? authorMid : undefined,
      durationSec: durationSec > 0 ? durationSec : undefined,
      viewCount: viewCount > 0 ? viewCount : undefined,
      danmakuCount: danmakuCount > 0 ? danmakuCount : undefined,
      source: source > 0 ? source : undefined,
      invalid: invalidFlag ? true : undefined
    };
    const showTitle: string = title !== '' ? title : badge;
    return {
      text: '[' + badge + '] ' + showTitle,
      summary: '[' + badge + '] ' + showTitle,
      card: card
    };
  }

  // msg_type=12：专栏推送
  if (msgType === 12) {
    const title: string = pickStr(['title', 'headline', 'content']);
    const summaryText: string = pickStr(['summary', 'desc', 'text']);
    let rawCover: string = pickStr(['cover', 'thumb', 'pic_url', 'pic']);
    if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
      const imgs: Object[] = parsed['image_urls'] as Object[];
      if (imgs.length > 0) {
        rawCover = asStr(imgs[0]).trim();
      }
    }
    const rid: number = pickNum(['rid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    const resolvedUrl: string = rawUrl !== '' ? rawUrl : (rid > 0 ? ('https://www.bilibili.com/read/cv' + String(rid)) : '');
    const card: WhisperCardPayload = {
      kind: 'article',
      badge: '专栏投稿',
      title: title !== '' ? title : '专栏推送',
      subtitle: summaryText !== title ? summaryText : '',
      cover: Format.imgUrl(rawCover, 640),
      bvid: '',
      aid: 0,
      articleId: rid > 0 ? String(rid) : undefined,
      url: resolvedUrl,
      author: pickStr(['author', 'uname'])
    };
    const showTitle: string = title !== '' ? title : '专栏推送';
    return {
      text: '[专栏] ' + showTitle,
      summary: '[专栏] ' + showTitle,
      card: card
    };
  }

  // msg_type=10 / 13 / 14 / 16 及其他结构化推送/通知/直播/自动回复/往期卡片
  const rawTitle: string = pickStr(['title', 'headline', 'reply_title']);
  let bodyText: string = pickStr(['text', 'content', 'desc', 'summary', 'attach_msg', 'reply_content', 'replay_content']);
  if (bodyText === '' && Array.isArray(parsed['modules'])) {
    const mods: Object[] = parsed['modules'] as Object[];
    const modParts: string[] = [];
    for (let mi = 0; mi < mods.length; mi++) {
      const mo: Record<string, Object> | null = asObj(mods[mi]);
      if (mo !== null) {
        const mt: string = asStr(mo['title']).trim();
        const md: string = asStr(mo['detail'] ?? mo['text'] ?? mo['content']).trim();
        if (mt !== '' && md !== '') {
          modParts.push(mt + '：' + md);
        } else if (mt !== '' || md !== '') {
          modParts.push(mt !== '' ? mt : md);
        }
      }
    }
    if (modParts.length > 0) {
      bodyText = modParts.join('\n');
    }
  }
  let rawCover: string = pickStr(['cover', 'pic_url', 'pic', 'thumb', 'image', 'img_url']);
  if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
    const imgs: Object[] = parsed['image_urls'] as Object[];
    if (imgs.length > 0) {
      rawCover = asStr(imgs[0]).trim();
    }
  }
  const cover: string = Format.imgUrl(rawCover, 640);
  const rawUrl: string = normalizeJumpUrl(pickStr(['jump_uri', 'jump_url', 'url', 'link', 'uri']));
  let bvid: string = pickStr(['bvid']);
  if (bvid === '' && rawUrl !== '') {
    bvid = extractBvidFromUrl(rawUrl);
  }
  const roomId: number = pickNum(['room_id', 'roomid']);
  const ridNum: number = pickNum(['rid', 'aid', 'id']);
  const isLiveCard: boolean = roomId > 0 || rawUrl.indexOf('live.bilibili.com') >= 0;
  const isVideoCard: boolean = !isLiveCard && (bvid !== '' || (msgType === 14 && ridNum > 0 && rawUrl.indexOf('/video/') >= 0));
  if (isVideoCard && bvid === '' && ridNum > 0) {
    bvid = avToBv(ridNum);
  }
  const hasCardSignals: boolean = isLiveCard || isVideoCard || rawTitle !== '' || cover !== '' || rawUrl !== '' ||
    msgType === 10 || msgType === 13 || msgType === 14 || msgType === 16;

  if (hasCardSignals && (rawTitle !== '' || cover !== '' || rawUrl !== '' || bvid !== '' || roomId > 0)) {
    let kind: string = 'notice';
    let badge: string = msgType === 10 ? '通知' : (msgType === 16 ? '精选推送' : '消息卡片');
    let resolvedUrl: string = rawUrl;
    if (isLiveCard) {
      kind = 'live';
      badge = '直播';
      if (resolvedUrl === '' && roomId > 0) {
        resolvedUrl = 'https://live.bilibili.com/' + String(roomId);
      }
    } else if (isVideoCard) {
      kind = 'video_push';
      badge = msgType === 16 ? '往期视频' : '视频推送';
      if (resolvedUrl === '' && bvid !== '') {
        resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
      }
    }
    const cardTitle: string = rawTitle !== '' ? rawTitle : (bodyText !== '' ? bodyText : badge);
    const cardSub: string = (rawTitle !== '' && bodyText !== '' && bodyText !== rawTitle) ? bodyText : '';
    const card: WhisperCardPayload = {
      kind: kind,
      badge: badge,
      title: cardTitle,
      subtitle: cardSub,
      cover: cover,
      bvid: bvid,
      aid: isVideoCard ? ridNum : 0,
      roomId: roomId > 0 ? roomId : undefined,
      url: resolvedUrl,
      author: pickStr(['author', 'uname', 'up_name']),
      durationSec: pickNum(['times', 'duration']) > 0 ? pickNum(['times', 'duration']) : undefined
    };
    return {
      text: cardTitle,
      summary: '[' + badge + '] ' + cardTitle,
      card: card
    };
  }

  const finalPlain: string = bodyText !== '' ? bodyText : (rawTitle !== '' ? rawTitle : '[富媒体消息]');
  return {
    text: finalPlain,
    summary: finalPlain
  };
}

export class BiliUserApi {
  private static upCollectionsCache: Map<number, UpCollectionsCacheEntry> = new Map<number, UpCollectionsCacheEntry>();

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
          isLiveReplay: BiliUserApi.isLiveReplayCollectionMeta('series', finalTitle, rawName, creator)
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
          isLiveReplay: BiliUserApi.isLiveReplayCollectionMeta('series', finalTitle, rawName, '')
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

  private static appendPortalUps(
    rawList: Object | undefined,
    liveByMid: Map<number, DynamicLiveUpItem>,
    ups: DynamicUpItem[]
  ): DynamicUpListMoreResult {
    const listObj: Record<string, Object> | null = asObj(rawList);
    let arr: Object | undefined = undefined;
    let hasMore: boolean = false;
    let offset: string = '';
    if (Array.isArray(rawList)) {
      arr = rawList;
    } else if (listObj !== null) {
      if (Array.isArray(listObj['items'])) {
        arr = listObj['items'];
        hasMore = listObj['has_more'] === true;
        offset = asStr(listObj['offset']);
      } else if (Array.isArray(listObj['up_list'])) {
        arr = listObj['up_list'];
        hasMore = listObj['has_more'] === true;
        offset = asStr(listObj['offset']);
      } else if (asObj(listObj['up_list']) !== null) {
        const inner: Record<string, Object> = asObj(listObj['up_list']) as Record<string, Object>;
        arr = inner['items'] ?? inner['list'];
        hasMore = inner['has_more'] === true;
        offset = asStr(inner['offset']);
      } else if (Array.isArray(listObj['list'])) {
        arr = listObj['list'];
      }
    }
    const added: DynamicUpItem[] = [];
    if (!Array.isArray(arr)) {
      return { ups: added, hasMore: false, offset: '' };
    }
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < ups.length; i++) {
      seen.add(ups[i].mid);
    }
    for (let i = 0; i < arr.length; i++) {
      const obj: Record<string, Object> | null = asObj(arr[i] as Object);
      if (obj === null) {
        continue;
      }
      const mid: number = asNum(obj['mid'] ?? obj['uid']);
      if (mid <= 0 || seen.has(mid)) {
        continue;
      }
      seen.add(mid);
      const liveHit: DynamicLiveUpItem | undefined = liveByMid.get(mid);
      const entry: DynamicUpItem = {
        mid: mid,
        uname: asStr(obj['uname'] ?? obj['name']),
        face: Format.imgUrl(asStr(obj['face']), 120),
        hasUpdate: obj['has_update'] === true,
        isLive: liveHit !== undefined,
        roomId: liveHit !== undefined ? liveHit.roomId : 0,
        liveTitle: liveHit !== undefined ? liveHit.title : ''
      };
      ups.push(entry);
      added.push(entry);
    }
    return { ups: added, hasMore: hasMore, offset: offset };
  }

  private static async resolveSelfMidForUpList(): Promise<number> {
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      return mid;
    }
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    const navRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
    if (navRes.ok && navRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(navRes.raw['data']);
      const navMid: number = d !== null ? asNum(d['mid']) : 0;
      if (navMid > 0) {
        BiliHttp.setCookiePair('DedeUserID', String(Math.floor(navMid)));
        return Math.floor(navMid);
      }
    }
    return 0;
  }

  static async fetchDynamicPortal(): Promise<DynamicPortalResult> {
    await BiliHttp.ensureBuvid();
    const portalParams: Record<string, string> = { 'up_list_more': '1', 'web_location': '333.1365' };
    const portalHeaders: Record<string, string> = { 'referer': 'https://t.bilibili.com/', 'origin': 'https://t.bilibili.com' };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
      portalParams,
      portalHeaders
    );
    if (!res.ok || res.raw === null) {
      res = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
        portalParams,
        portalHeaders
      );
    }
    const liveUps: DynamicLiveUpItem[] = [];
    const liveByMid: Map<number, DynamicLiveUpItem> = new Map<number, DynamicLiveUpItem>();
    const ups: DynamicUpItem[] = [];
    let upHasMore: boolean = false;
    let upOffset: string = '';

    if (res.ok && res.raw !== null) {
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const liveUsersObj: Record<string, Object> | null = data !== null ? asObj(data['live_users']) : null;
      const liveRaw = liveUsersObj !== null ? liveUsersObj['items'] : undefined;
      if (Array.isArray(liveRaw)) {
        for (let i = 0; i < liveRaw.length; i++) {
          const obj: Record<string, Object> | null = asObj(liveRaw[i] as Object);
          if (obj === null) {
            continue;
          }
          const mid: number = asNum(obj['mid']);
          let roomId: number = asNum(obj['room_id']);
          if (roomId <= 0) {
            const jumpUrl: string = asStr(obj['jump_url']);
            const m: RegExpMatchArray | null = jumpUrl.match(/live\.bilibili\.com\/(\d+)/);
            if (m !== null && m.length > 1) {
              roomId = asNum(m[1]);
            }
          }
          if (roomId <= 0) {
            continue;
          }
          const entry: DynamicLiveUpItem = {
            mid: mid,
            uname: asStr(obj['uname']),
            face: Format.imgUrl(asStr(obj['face']), 120),
            roomId: roomId,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(asStr(obj['face']), 120)
          };
          liveUps.push(entry);
          if (mid > 0) {
            liveByMid.set(mid, entry);
          }
        }
      }

      // up_list_more=1 时 B 站返回 { items: [...], has_more, offset } 对象，兼容直接数组结构
      const meta: DynamicUpListMoreResult = BiliUserApi.appendPortalUps(
        data !== null ? data['up_list'] : undefined,
        liveByMid,
        ups
      );
      upHasMore = meta.hasMore;
      upOffset = meta.offset;
    }

    // 兜底 1：部分账号带 up_list_more=1 时 portal 可能省略 up_list，不带该参数补拉一次
    if (ups.length === 0 && BiliHttp.hasLoginCookie()) {
      const p2: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
        { 'web_location': '333.1365' },
        portalHeaders
      );
      if (p2.ok && p2.raw !== null) {
        const d2: Record<string, Object> | null = asObj(p2.raw['data']);
        const meta2: DynamicUpListMoreResult = BiliUserApi.appendPortalUps(
          d2 !== null ? d2['up_list'] : undefined,
          liveByMid,
          ups
        );
        if (meta2.offset !== '') {
          upHasMore = meta2.hasMore;
          upOffset = meta2.offset;
        }
      }
    }

    // 兜底 2：使用新版 uplist 接口（普通 + WBI 双试）
    if (ups.length === 0 && BiliHttp.hasLoginCookie()) {
      const uParams: Record<string, string> = { 'platform': 'web', 'web_location': '333.1365' };
      let uRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/uplist',
        uParams,
        portalHeaders
      );
      if (!uRes.ok || uRes.raw === null) {
        uRes = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/uplist',
          uParams,
          portalHeaders
        );
      }
      if (uRes.ok && uRes.raw !== null) {
        const metaU: DynamicUpListMoreResult = BiliUserApi.appendPortalUps(uRes.raw['data'], liveByMid, ups);
        upHasMore = metaU.hasMore;
        upOffset = metaU.offset;
      }
    }

    // 兜底 3：若动态门户均未返回关注 UP，自动按常访问顺序拉取用户关注列表，确保顶部 UP 栏永远可用
    if (ups.length === 0 && BiliHttp.hasLoginCookie()) {
      const selfMid: number = await BiliUserApi.resolveSelfMidForUpList();
      if (selfMid > 0) {
        const folRes: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/relation/followings',
          {
            'vmid': String(selfMid),
            'pn': '1',
            'ps': '50',
            'order': 'desc',
            'order_type': 'attention'
          },
          { 'referer': 'https://space.bilibili.com/' + String(selfMid) + '/fans/follow' }
        );
        if (folRes.ok && folRes.raw !== null) {
          BiliUserApi.appendPortalUps(folRes.raw['data'], liveByMid, ups);
        }
      }
    }

    // 若动态 portal 未返回开播列表，使用直播关注接口兜底一次，确保动态页顶部可见正在直播的关注 UP
    if (liveUps.length === 0 && BiliHttp.hasLoginCookie()) {
      const fRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-ucenter/user/following',
        { 'page': '1', 'page_size': '29', 'ignoreRecord': '1', 'hit_ab': 'true' },
        { 'referer': 'https://live.bilibili.com/' }
      );
      if (fRes.ok && fRes.raw !== null) {
        const fd: Record<string, Object> | null = asObj(fRes.raw['data']);
        const flist = fd !== null ? fd['list'] : undefined;
        if (Array.isArray(flist)) {
          for (let i = 0; i < flist.length; i++) {
            const obj: Record<string, Object> | null = asObj(flist[i] as Object);
            if (obj === null || asNum(obj['live_status']) !== 1) {
              continue;
            }
            const roomId: number = asNum(obj['roomid'] ?? obj['room_id']);
            const mid: number = asNum(obj['uid']);
            if (roomId <= 0) {
              continue;
            }
            const entry: DynamicLiveUpItem = {
              mid: mid,
              uname: asStr(obj['uname']),
              face: Format.imgUrl(asStr(obj['face']), 120),
              roomId: roomId,
              title: Format.stripHtml(asStr(obj['title'])),
              cover: Format.imgUrl(asStr(obj['room_cover'] ?? obj['cover'] ?? obj['face']), 480)
            };
            liveUps.push(entry);
            if (mid > 0) {
              liveByMid.set(mid, entry);
            }
          }
          if (liveUps.length > 0 && ups.length > 0) {
            for (let i = 0; i < ups.length; i++) {
              const hit: DynamicLiveUpItem | undefined = liveByMid.get(ups[i].mid);
              if (hit !== undefined) {
                ups[i].isLive = true;
                ups[i].roomId = hit.roomId;
                ups[i].liveTitle = hit.title;
              }
            }
          }
        }
      }
    }

    // 兜底 4：若仍为空但存在已关注的开播 UP，直接合并进顶部 UP 列表
    if (ups.length === 0 && liveUps.length > 0) {
      for (let i = 0; i < liveUps.length; i++) {
        const lu: DynamicLiveUpItem = liveUps[i];
        if (lu.mid > 0) {
          ups.push({
            mid: lu.mid,
            uname: lu.uname,
            face: lu.face,
            hasUpdate: true,
            isLive: true,
            roomId: lu.roomId,
            liveTitle: lu.title
          });
        }
      }
    }

    if (ups.length > 0) {
      const mids: number[] = [];
      for (let i = 0; i < ups.length; i++) {
        mids.push(ups[i].mid);
      }
      PrefsStore.saveFollowedMids(mids);
    }
    return { ups: ups, liveUps: liveUps, upHasMore: upHasMore, upOffset: upOffset };
  }

  /** 分页加载更多关注 UP（供动态顶部 UP 栏横滑到底自动补拉） */
  static async fetchDynamicUpListMore(
    offset: string,
    liveUps: DynamicLiveUpItem[]
  ): Promise<DynamicUpListMoreResult> {
    if (offset.trim() === '' || !BiliHttp.hasLoginCookie()) {
      return { ups: [], hasMore: false, offset: '' };
    }
    await BiliHttp.ensureBuvid();
    const portalHeaders: Record<string, string> = { 'referer': 'https://t.bilibili.com/', 'origin': 'https://t.bilibili.com' };
    const uParams: Record<string, string> = {
      'offset': offset.trim(),
      'platform': 'web',
      'web_location': '333.1365'
    };
    let uRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/uplist',
      uParams,
      portalHeaders
    );
    if (!uRes.ok || uRes.raw === null) {
      uRes = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/uplist',
        uParams,
        portalHeaders
      );
    }
    if (!uRes.ok || uRes.raw === null) {
      return { ups: [], hasMore: false, offset: '' };
    }
    const liveByMid: Map<number, DynamicLiveUpItem> = new Map<number, DynamicLiveUpItem>();
    for (let i = 0; i < liveUps.length; i++) {
      if (liveUps[i].mid > 0) {
        liveByMid.set(liveUps[i].mid, liveUps[i]);
      }
    }
    const collected: DynamicUpItem[] = [];
    const meta: DynamicUpListMoreResult = BiliUserApi.appendPortalUps(uRes.raw['data'], liveByMid, collected);
    return { ups: collected, hasMore: meta.hasMore, offset: meta.offset };
  }

  static async fetchDynamicUpList(): Promise<DynamicUpItem[]> {
    const portal: DynamicPortalResult = await BiliUserApi.fetchDynamicPortal();
    return portal.ups;
  }

  private static async fetchDynamicFeedSinglePage(
    hostMid: number,
    type: string,
    offset: string,
    pageNum: number,
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<RawDynPageResult> {
    const resolvedType: string = hostMid > 0 ? 'all' : (type !== '' ? type : 'all');
    const params: Record<string, string> = {
      'timezone_offset': '-480',
      'type': resolvedType,
      'platform': 'web',
      'page': String(Math.max(1, pageNum)),
      'web_location': '333.1365',
      'features': DYN_FEED_FEATURES
    };
    if (hostMid > 0) {
      params['host_mid'] = String(hostMid);
    }
    if (offset !== '') {
      params['offset'] = offset;
    }
    const dynHeaders: Record<string, string> = {
      'referer': 'https://t.bilibili.com/',
      'origin': 'https://t.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all',
      params,
      dynHeaders
    );
    if ((!res.ok || res.raw === null) && hostMid > 0 && res.code !== 4101132) {
      const fb: DynamicFeedPage = await BiliUserApi.fetchUpDynamics(
        hostMid,
        offset,
        fallbackAuthorName,
        fallbackAuthorFace
      );
      return {
        items: fb.items,
        rawCount: fb.items.length,
        offset: fb.offset,
        hasMore: fb.hasMore,
        error: fb.error,
        noData: false
      };
    }

    // 失败或首页遭遇静默空包（非 4101132 无数据）时，依次降级为精简参数（对齐 PiliPlus）与 WBI 签名重试
    const shouldRetry: boolean = !res.ok || res.raw === null ||
      (offset === '' && !hasRawDynamicItems(res) && res.code !== 4101132);
    if (shouldRetry && res.code !== 4101132) {
      const minParams: Record<string, string> = {
        'type': resolvedType,
        'features': DYN_FEED_FEATURES
      };
      if (hostMid > 0) {
        minParams['host_mid'] = String(hostMid);
      }
      if (offset !== '') {
        minParams['offset'] = offset;
      }
      const minRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all',
        minParams,
        { 'referer': 'https://www.bilibili.com/' }
      );
      if (hasRawDynamicItems(minRes) || (!res.ok && minRes.ok)) {
        res = minRes;
      } else if (minRes.code === 4101132) {
        res = minRes;
      }
      if (!hasRawDynamicItems(res) && res.code !== 4101132) {
        const wbiRes: HttpJsonResult = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all',
          params,
          dynHeaders
        );
        if (hasRawDynamicItems(wbiRes) || (!res.ok && wbiRes.ok) || wbiRes.code === 4101132) {
          res = wbiRes;
        }
      }
      if ((!res.ok || res.raw === null || !hasRawDynamicItems(res)) && hostMid > 0 && res.code !== 4101132) {
        const fb: DynamicFeedPage = await BiliUserApi.fetchUpDynamics(
          hostMid,
          offset,
          fallbackAuthorName,
          fallbackAuthorFace
        );
        if (fb.items.length > 0 || !res.ok) {
          return {
            items: fb.items,
            rawCount: fb.items.length,
            offset: fb.offset,
            hasMore: fb.hasMore,
            error: fb.error,
            noData: false
          };
        }
      }
    }

    if (res.code === 4101132) {
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '', noData: true };
    }
    if (!res.ok || res.raw === null) {
      DiagLog.record('DYN', 'feed/all fail type=' + resolvedType + ' http=' + String(res.statusCode) + ' code=' + String(res.code));
      return {
        items: [],
        rawCount: 0,
        offset: '',
        hasMore: false,
        error: res.message !== '' ? res.message : '加载动态失败',
        noData: false
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      DiagLog.record('DYN', 'feed/all null data type=' + resolvedType + ' code=' + String(res.code));
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '', noData: true };
    }
    const rawItems = data['items'];
    const out: DynamicFeedItem[] = [];
    if (Array.isArray(rawItems)) {
      for (let i = 0; i < rawItems.length; i++) {
        const obj: Record<string, Object> | null = asObj(rawItems[i] as Object);
        if (obj !== null) {
          const parsed: DynamicFeedItem | null = parseDynamicItem(obj);
          if (parsed !== null) {
            out.push(parsed);
          }
        }
      }
    }
    return {
      items: HomeFilterEngine.filterDynamics(out, hostMid > 0),
      rawCount: out.length,
      offset: asStr(data['offset']),
      hasMore: data['has_more'] === true,
      error: '',
      noData: out.length === 0
    };
  }

  static async fetchDynamicFeed(
    hostMid: number = 0,
    type: string = 'all',
    offset: string = '',
    pageNum: number = 1,
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<DynamicFeedPage> {
    await BiliHttp.ensureBuvid();
    let curOffset: string = offset;
    let curPage: number = Math.max(1, pageNum);
    let totalRawCount: number = 0;
    let lastPage: RawDynPageResult = {
      items: [],
      rawCount: 0,
      offset: '',
      hasMore: false,
      error: '',
      noData: false
    };

    // 若服务端返回了动态但整页被本地屏蔽规则过滤完，自动向后补拉最多 2 页（对齐 PiliPlus loadNext）
    for (let attempt = 0; attempt < 3; attempt++) {
      lastPage = await BiliUserApi.fetchDynamicFeedSinglePage(
        hostMid,
        type,
        curOffset,
        curPage,
        fallbackAuthorName,
        fallbackAuthorFace
      );
      totalRawCount += lastPage.rawCount;
      if (lastPage.error !== '' || lastPage.items.length > 0 || lastPage.rawCount === 0) {
        break;
      }
      if (!lastPage.hasMore || lastPage.offset === '' || lastPage.offset === curOffset) {
        break;
      }
      curOffset = lastPage.offset;
      curPage += 1;
    }

    if (lastPage.error !== '') {
      return { items: [], offset: lastPage.offset, hasMore: lastPage.hasMore, error: lastPage.error };
    }
    if (lastPage.items.length === 0 && totalRawCount > 0) {
      DiagLog.record('DYN', 'feed filtered all raw=' + String(totalRawCount) + ' type=' + type);
      return {
        items: [],
        offset: lastPage.offset,
        hasMore: lastPage.hasMore,
        error: '当前动态已被过滤规则隐藏，可在设置 → 动态与评论过滤中调整'
      };
    }
    if (lastPage.items.length === 0 && offset === '' && totalRawCount === 0 && !lastPage.noData) {
      DiagLog.record('DYN', 'feed empty type=' + type + ' host=' + String(hostMid > 0));
    }
    return {
      items: lastPage.items,
      offset: lastPage.offset,
      hasMore: lastPage.hasMore,
      error: ''
    };
  }

  /** 拉取指定 UP 主空间的动态列表（登录优先全量空间流，412/游客无缝降级至 opus 空间动态） */
  static async fetchUpDynamics(
    hostMid: number,
    offset: string = '',
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<DynamicFeedPage> {
    if (hostMid <= 0) {
      return { items: [], offset: '', hasMore: false, error: '' };
    }
    const blockGoods: boolean = PrefsStore.settings().blockGoodsDyn;
    const params: Record<string, string> = {
      'host_mid': String(hostMid),
      'timezone_offset': '-480',
      'features': DYN_FEED_FEATURES,
      'web_location': '333.999'
    };
    if (offset !== '') {
      params['offset'] = offset;
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/space',
      params,
      { 'referer': 'https://space.bilibili.com/' + String(hostMid) + '/dynamic' }
    );
    if (res.ok && res.raw !== null) {
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const rawItems = data !== null ? data['items'] : undefined;
      if (data !== null && Array.isArray(rawItems) && rawItems.length > 0) {
        const out: DynamicFeedItem[] = [];
        for (let i = 0; i < rawItems.length; i++) {
          const obj: Record<string, Object> | null = asObj(rawItems[i] as Object);
          if (obj !== null) {
            const parsed: DynamicFeedItem | null = parseDynamicItem(obj);
            if (parsed !== null) {
              out.push(parsed);
            }
          }
        }
        return {
          items: HomeFilterEngine.filterDynamics(out, true),
          offset: asStr(data['offset']),
          hasMore: data['has_more'] === true,
          error: ''
        };
      }
    }

    // 游客或 Web 空间流受 412 风控时，回退 B 站无风控 opus 空间动态接口（点击任意卡片由 detail 补全完整正文/图片/评论）
    const opParams: Record<string, string> = {
      'host_mid': String(hostMid),
      'page': '1'
    };
    if (offset !== '') {
      opParams['offset'] = offset;
    }
    const opRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/opus/feed/space',
      opParams,
      { 'referer': 'https://space.bilibili.com/' + String(hostMid) + '/dynamic' }
    );
    if (!opRes.ok || opRes.raw === null) {
      return { items: [], offset: '', hasMore: false, error: opRes.message !== '' ? opRes.message : '加载 UP 动态失败' };
    }
    const opData: Record<string, Object> | null = asObj(opRes.raw['data']);
    if (opData === null) {
      return { items: [], offset: '', hasMore: false, error: '' };
    }
    const opItems = opData['items'];
    const opOut: DynamicFeedItem[] = [];
    if (Array.isArray(opItems)) {
      for (let i = 0; i < opItems.length; i++) {
        const obj: Record<string, Object> | null = asObj(opItems[i] as Object);
        if (obj === null) {
          continue;
        }
        const oid: string = asStr(obj['opus_id']);
        if (oid === '') {
          continue;
        }
        const imgs: string[] = [];
        const cov: Record<string, Object> | null = asObj(obj['cover']);
        if (cov !== null) {
          const cu: string = Format.imgUrl(asStr(cov['url']), 720);
          if (cu !== '') {
            imgs.push(cu);
          }
        }
        const statObj: Record<string, Object> | null = asObj(obj['stat']);
        const authObj: Record<string, Object> | null = asObj(obj['author']);
        const opContent: string = asStr(obj['content']);
        const opQa: DynamicQaJumpInfo | undefined = extractUpowerQaFromText(opContent, hostMid);
        opOut.push({
          id: oid,
          type: 'DYNAMIC_TYPE_OPUS',
          authorMid: hostMid,
          authorName: authObj !== null && asStr(authObj['name']) !== '' ? asStr(authObj['name']) : fallbackAuthorName,
          authorFace: authObj !== null && asStr(authObj['face']) !== ''
            ? Format.imgUrl(asStr(authObj['face']), 120)
            : fallbackAuthorFace,
          pubTime: asStr(obj['pub_time']),
          pubAction: '发布了动态',
          text: opContent,
          images: imgs,
          videoBvid: '',
          videoAid: 0,
          videoTitle: '',
          videoCover: '',
          videoDurationText: '',
          videoPlayText: '',
          likeCount: statObj !== null ? asNum(statObj['like']) : 0,
          commentCount: 0,
          forwardCount: 0,
          isLiked: false,
          commentOid: '',
          commentType: 11,
          origAuthorName: '',
          origText: '',
          origVideoBvid: '',
          origVideoTitle: '',
          origVideoCover: '',
          isChargeOnly: opQa !== undefined ? true : undefined,
          upowerQa: opQa
        });
      }
    }
    return {
      items: opOut,
      offset: asStr(opData['offset']),
      hasMore: opData['has_more'] === true,
      error: ''
    };
  }

  /** 拉取单条动态完整详情（优先无 412 直连 detail，补全长文本/全部图片/转发正文/评论 oid） */
  static async fetchDynamicDetail(dynId: string): Promise<DynamicFeedItem | null> {
    if (dynId === '') {
      return null;
    }
    const params: Record<string, string> = {
      'id': dynId,
      'timezone_offset': '-480',
      'features': DYN_FEED_FEATURES
    };
    const hdr: Record<string, string> = { 'referer': 'https://t.bilibili.com/' + dynId };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail',
      params,
      hdr
    );
    if (!res.ok || res.raw === null) {
      res = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail',
        params,
        hdr
      );
    }
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const itemObj: Record<string, Object> | null = data !== null ? asObj(data['item']) : null;
    return itemObj !== null ? parseDynamicItem(itemObj) : null;
  }

  static async thumbDynamic(dynId: string, like: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || dynId === '') {
      return false;
    }
    const payload: DynThumbPayload = { dyn_id_str: dynId, up: like ? 1 : 2, spmid: '333.1365.0.0' };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/dyn/thumb',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/' }
    );
    return res.ok;
  }

  /** 预约 / 取消预约动态活动卡片（/x/dynamic/feed/reserve/click） */
  static async clickDynamicReserve(
    reserveId: number,
    curBtnStatus: number,
    dynamicIdStr: string,
    reserveTotal: number
  ): Promise<DynamicReserveClickResult> {
    const safeStatus: number = curBtnStatus > 0 ? curBtnStatus : 1;
    const safeTotal: number = Math.max(0, reserveTotal);
    const csrf: string = BiliHttp.csrfToken();
    if (!BiliHttp.hasLoginCookie() || csrf === '') {
      return {
        ok: false,
        finalBtnStatus: safeStatus,
        reserveUpdate: safeTotal,
        descUpdate: '',
        toast: '',
        message: '请先登录 B 站账号后再预约'
      };
    }
    if (reserveId <= 0 || dynamicIdStr === '') {
      return {
        ok: false,
        finalBtnStatus: safeStatus,
        reserveUpdate: safeTotal,
        descUpdate: '',
        toast: '',
        message: '预约参数无效'
      };
    }
    await BiliHttp.ensureBuvid();
    const payload: DynReserveClickPayload = {
      reserve_id: reserveId,
      cur_btn_status: safeStatus,
      dynamic_id_str: dynamicIdStr,
      reserve_total: safeTotal
    };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/reserve/click',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/', 'origin': 'https://t.bilibili.com' }
    );
    if (!res.ok || res.raw === null) {
      return {
        ok: false,
        finalBtnStatus: safeStatus,
        reserveUpdate: safeTotal,
        descUpdate: '',
        toast: '',
        message: res.message !== '' ? res.message : '预约操作失败，请稍后重试'
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return {
        ok: false,
        finalBtnStatus: safeStatus,
        reserveUpdate: safeTotal,
        descUpdate: '',
        toast: '',
        message: '预约响应异常，请刷新重试'
      };
    }
    const finalStatus: number = asNum(data['final_btn_status'], -1);
    if (finalStatus < 0) {
      return {
        ok: false,
        finalBtnStatus: safeStatus,
        reserveUpdate: safeTotal,
        descUpdate: '',
        toast: '',
        message: '预约状态返回不完整，请刷新查看'
      };
    }
    const reserveUpdate: number = data['reserve_update'] !== undefined && data['reserve_update'] !== null
      ? Math.max(0, asNum(data['reserve_update'], safeTotal))
      : safeTotal;
    const descUpdate: string = asStr(data['desc_update']).trim();
    const toast: string = asStr(data['toast']).trim();
    return {
      ok: true,
      finalBtnStatus: finalStatus,
      reserveUpdate: reserveUpdate,
      descUpdate: descUpdate,
      toast: toast,
      message: ''
    };
  }

  static async fetchHistory(
    max: number = 0,
    viewAt: number = 0,
    ps: number = 30,
    historyType: string = 'all',
    business: string = ''
  ): Promise<HistoryPageResult> {
    const safePs: number = Math.max(1, Math.min(30, ps));
    const reqParams: Record<string, string> = {
      'type': historyType !== '' ? historyType : 'all',
      'ps': String(safePs),
      'max': String(max),
      'view_at': String(viewAt)
    };
    if (business !== '') {
      reqParams['business'] = business;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/history/cursor',
      reqParams
    );
    if (!res.ok || res.raw === null) {
      return { items: [], nextMax: 0, nextViewAt: 0, nextBusiness: '', hasMore: false, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return { items: [], nextMax: 0, nextViewAt: 0, nextBusiness: '', hasMore: false, ok: false };
    }
    const cursor: Record<string, Object> | null = asObj(data['cursor']);
    const list = data['list'];
    const rawCount: number = Array.isArray(list) ? list.length : 0;
    const out: VideoCardItem[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const obj: Record<string, Object> | null = asObj(list[i] as Object);
        if (obj === null) {
          continue;
        }
        const hist: Record<string, Object> | null = asObj(obj['history']);
        const itemBiz: string = hist !== null && asStr(hist['business']) !== ''
          ? asStr(hist['business'])
          : asStr(obj['business']);
        const oid: number = hist !== null ? asNum(hist['oid']) : 0;
        const viewAtSec: number = asNum(obj['view_at']);
        const coverRaw: string = asStr(obj['cover']) !== '' ? asStr(obj['cover']) : asStr(obj['covers']);

        if (itemBiz === 'live') {
          if (historyType === 'archive' || oid <= 0) {
            continue;
          }
          const liveSt: number = asNum(obj['live_status'], 0);
          const badgeRaw: string = asStr(obj['badge']);
          const liveBadge: string = liveSt === 1
            ? '直播中'
            : (liveSt === 2 ? '轮播中' : (badgeRaw !== '' && badgeRaw !== '直播' ? badgeRaw : '未开播'));
          out.push({
            id: 'his_live_' + oid + '_' + viewAtSec + '_' + i,
            bvid: '',
            aid: oid,
            cid: 0,
            title: asStr(obj['title']) !== '' ? asStr(obj['title']) : ('直播间 ' + oid),
            cover: Format.imgUrl(coverRaw, 480),
            ownerName: asStr(obj['author_name']),
            ownerMid: asNum(obj['author_mid']),
            ownerFace: Format.imgUrl(asStr(obj['author_face']), 100),
            viewCount: 0,
            danmakuCount: 0,
            likeCount: 0,
            duration: 0,
            pubdate: viewAtSec,
            tname: asStr(obj['tag_name']) !== '' ? asStr(obj['tag_name']) : '直播',
            badgeText: liveBadge,
            isLive: true,
            roomId: oid,
            progressSec: 0,
            historyBusiness: 'live',
            liveStatus: liveSt
          });
          continue;
        }

        if (historyType === 'live') {
          continue;
        }
        const bvid: string = hist !== null ? asStr(hist['bvid']) : '';
        const uriStr: string = asStr(obj['uri']);
        const histEpIdRaw: number = hist !== null ? asNum(hist['epid']) : 0;
        const epUriMatch: RegExpMatchArray | null = uriStr.match(/(?:\/bangumi\/play\/ep|\/pgc\/season\/ep\/)(\d+)/i);
        const ssUriMatch: RegExpMatchArray | null = uriStr.match(/(?:\/bangumi\/play\/ss|\/pgc\/season\/)(\d+)/i);
        const parsedEpId: number = histEpIdRaw > 0
          ? Math.floor(histEpIdRaw)
          : (epUriMatch !== null && epUriMatch.length > 1 ? Math.floor(Number(epUriMatch[1])) : 0);
        const kidNum: number = asNum(obj['kid']);
        const parsedSeasonId: number = ssUriMatch !== null && ssUriMatch.length > 1
          ? Math.floor(Number(ssUriMatch[1]))
          : (itemBiz === 'pgc' ? (kidNum > 0 ? Math.floor(kidNum) : (oid > 0 ? Math.floor(oid) : 0)) : 0);
        const isPgcItem: boolean = itemBiz === 'pgc' || parsedEpId > 0 || parsedSeasonId > 0;
        if (bvid === '' && !(isPgcItem && (parsedEpId > 0 || parsedSeasonId > 0))) {
          continue;
        }
        const prog: number = asNum(obj['progress']);
        const dur: number = asNum(obj['duration']);
        const badgeRaw: string = asStr(obj['badge']);
        const showTitle: string = asStr(obj['show_title']);
        const rawTitle: string = asStr(obj['title']);
        const displayTitle: string = (isPgcItem && showTitle !== '' && rawTitle !== '' && rawTitle.indexOf(showTitle) < 0)
          ? (rawTitle + ' ' + showTitle)
          : (rawTitle !== '' ? rawTitle : showTitle);
        const histRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj) ||
          ChargeContentLabel.isChargeBadgeText(badgeRaw);
        if (histRawCharge && bvid !== '') {
          ChargeContentLabel.rememberVideoCharge(bvid, true);
        }
        const histIsCharge: boolean = histRawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
        const itemIdKey: string = bvid !== ''
          ? bvid
          : (parsedEpId > 0 ? ('ep' + String(parsedEpId)) : ('ss' + String(parsedSeasonId)));
        out.push({
          id: 'his_' + itemIdKey + '_' + viewAtSec + '_' + i,
          bvid: bvid,
          aid: oid,
          cid: hist !== null ? asNum(hist['cid']) : 0,
          title: displayTitle,
          cover: Format.imgUrl(coverRaw, 480),
          ownerName: asStr(obj['author_name']) !== '' ? asStr(obj['author_name']) : (isPgcItem ? (badgeRaw !== '' ? badgeRaw : '番剧') : ''),
          ownerMid: asNum(obj['author_mid']),
          ownerFace: Format.imgUrl(asStr(obj['author_face']), 100),
          viewCount: 0,
          danmakuCount: 0,
          likeCount: 0,
          duration: dur,
          pubdate: viewAtSec,
          tname: asStr(obj['tag_name']) !== '' ? asStr(obj['tag_name']) : (isPgcItem ? badgeRaw : ''),
          badgeText: prog < 0 ? '已看完' : (isPgcItem ? badgeRaw : ''),
          isLive: false,
          roomId: 0,
          progressSec: prog < 0 ? dur : prog,
          isChargeOnly: histIsCharge ? true : undefined,
          historyBusiness: itemBiz !== '' ? itemBiz : (isPgcItem ? 'pgc' : 'archive'),
          isBangumi: isPgcItem ? true : undefined,
          seasonId: parsedSeasonId > 0 ? parsedSeasonId : undefined,
          epId: parsedEpId > 0 ? parsedEpId : undefined
        });
      }
    }
    const nextMaxVal: number = cursor !== null ? asNum(cursor['max']) : 0;
    const nextViewAtVal: number = cursor !== null ? asNum(cursor['view_at']) : 0;
    const nextBizVal: string = cursor !== null ? asStr(cursor['business']) : '';
    const cursorPs: number = cursor !== null ? asNum(cursor['ps'], -1) : -1;
    const cursorAdvanced: boolean = nextMaxVal > 0 &&
      (nextMaxVal !== max || nextViewAtVal !== viewAt || nextBizVal !== business);
    return {
      items: out,
      nextMax: nextMaxVal,
      nextViewAt: nextViewAtVal,
      nextBusiness: nextBizVal,
      hasMore: rawCount > 0 && cursorAdvanced && cursorPs !== 0,
      ok: true
    };
  }

  /** 上报进入直播间以写入 B 站云端直播观看历史（无痕模式下自动跳过） */
  static async reportLiveRoomEntry(roomId: number): Promise<boolean> {
    if (roomId <= 0 || PrefsStore.settings().incognitoMode || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/room/v1/Room/room_entry_action',
      {
        'room_id': String(roomId),
        'platform': 'pc',
        'csrf': csrf,
        'csrf_token': csrf
      },
      { 'referer': 'https://live.bilibili.com/' + String(roomId) }
    );
    return res.ok;
  }

  /** 拉取直播间基础信息（标题、封面、主播、分区与开播状态），用于直播间主播入口与本地历史补全 */
  static async fetchLiveRoomBrief(roomId: number): Promise<LiveRoomBrief | null> {
    if (roomId <= 0) {
      return null;
    }
    await BiliHttp.ensureBuvid();
    const liveHeaders: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/index/getInfoByRoom',
      { 'room_id': String(roomId) },
      liveHeaders
    );
    if ((!res.ok || res.raw === null) && BiliHttp.hasLoginCookie()) {
      res = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/index/getInfoByRoom',
        { 'room_id': String(roomId) },
        {
          'referer': 'https://live.bilibili.com/' + String(roomId),
          'origin': 'https://live.bilibili.com',
          '__guest__': '1'
        }
      );
    }
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return null;
    }
    const roomInfo: Record<string, Object> | null = asObj(data['room_info']);
    const anchorInfo: Record<string, Object> | null = asObj(data['anchor_info']);
    const baseInfo: Record<string, Object> | null = anchorInfo !== null ? asObj(anchorInfo['base_info']) : null;
    if (roomInfo === null) {
      return null;
    }
    const realId: number = asNum(roomInfo['room_id'], roomId);
    const rawCover: string = asStr(roomInfo['cover']) !== ''
      ? asStr(roomInfo['cover'])
      : asStr(roomInfo['keyframe']);
    return {
      roomId: realId > 0 ? realId : roomId,
      title: asStr(roomInfo['title']),
      cover: Format.imgUrl(rawCover, 480),
      ownerName: baseInfo !== null ? asStr(baseInfo['uname']) : '',
      ownerMid: asNum(roomInfo['uid']),
      ownerFace: baseInfo !== null ? Format.imgUrl(asStr(baseInfo['face']), 100) : '',
      areaName: asStr(roomInfo['area_name']) !== '' ? asStr(roomInfo['area_name']) : asStr(roomInfo['parent_area_name']),
      liveStatus: asNum(roomInfo['live_status'], 0)
    };
  }

  /**
   * 批量拉取多个直播间的实时开播状态与基础信息（支持短号/长号与 UID 兜底，游客态与登录态均可调用）：
   * - 主通道：`/xlive/web-room/v1/index/getRoomBaseInfo`（一次最多 30 个房间号，直接返回真实 `live_status`、标题、封面、在线人气）；
   * - 兜底通道：对仍未命中的主播 UID 调用 `/room/v1/Room/get_status_info_by_uids` 补全状态。
   */
  static async fetchLiveRoomsStatusBatch(
    roomIds: number[],
    uids: number[] = []
  ): Promise<LiveRoomsStatusBatchResult> {
    const byRoomId: Map<number, LiveRoomBrief> = new Map<number, LiveRoomBrief>();
    const byUid: Map<number, LiveRoomBrief> = new Map<number, LiveRoomBrief>();

    const uniqRooms: number[] = [];
    const seenRooms: Set<number> = new Set<number>();
    for (let i = 0; i < roomIds.length; i++) {
      const rid: number = Math.floor(roomIds[i]);
      if (rid > 0 && !seenRooms.has(rid)) {
        seenRooms.add(rid);
        uniqRooms.push(rid);
      }
    }

    const roomChunkSize: number = 30;
    for (let offset = 0; offset < uniqRooms.length; offset += roomChunkSize) {
      const qsParts: string[] = ['req_biz=web_room_componet'];
      const end: number = Math.min(uniqRooms.length, offset + roomChunkSize);
      for (let j = offset; j < end; j++) {
        qsParts.push('room_ids=' + String(uniqRooms[j]));
      }
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_LIVE_BASE + '/xlive/web-room/v1/index/getRoomBaseInfo?' + qsParts.join('&'),
          undefined,
          { 'referer': 'https://live.bilibili.com/' }
        );
        if (!res.ok || res.raw === null) {
          continue;
        }
        const data: Record<string, Object> | null = asObj(res.raw['data']);
        const roomMap: Record<string, Object> | null = data !== null ? asObj(data['by_room_ids']) : null;
        if (roomMap === null) {
          continue;
        }
        const keys: string[] = Object.keys(roomMap);
        for (let k = 0; k < keys.length; k++) {
          const obj: Record<string, Object> | null = asObj(roomMap[keys[k]]);
          if (obj === null) {
            continue;
          }
          const realId: number = asNum(obj['room_id'], asNum(keys[k], 0));
          const shortId: number = asNum(obj['short_id'], 0);
          const uid: number = asNum(obj['uid'], 0);
          if (realId <= 0 && uid <= 0) {
            continue;
          }
          const rawCover: string = asStr(obj['cover']) !== ''
            ? asStr(obj['cover'])
            : asStr(obj['keyframe']);
          const areaName: string = asStr(obj['area_name']) !== ''
            ? asStr(obj['area_name'])
            : asStr(obj['parent_area_name']);
          const brief: LiveRoomBrief = {
            roomId: realId,
            shortId: shortId > 0 ? shortId : undefined,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(rawCover, 480),
            ownerName: asStr(obj['uname']),
            ownerMid: uid,
            ownerFace: '',
            areaName: areaName,
            liveStatus: asNum(obj['live_status'], 0),
            online: asNum(obj['online'], 0)
          };
          if (realId > 0) {
            byRoomId.set(realId, brief);
          }
          if (shortId > 0) {
            byRoomId.set(shortId, brief);
          }
          if (uid > 0) {
            byUid.set(uid, brief);
          }
        }
      } catch (_e) {
      }
    }

    const missingUids: number[] = [];
    const seenUids: Set<number> = new Set<number>();
    for (let i = 0; i < uids.length; i++) {
      const uid: number = Math.floor(uids[i]);
      if (uid > 0 && !seenUids.has(uid) && !byUid.has(uid)) {
        seenUids.add(uid);
        missingUids.push(uid);
      }
    }

    const uidChunkSize: number = 40;
    for (let offset = 0; offset < missingUids.length; offset += uidChunkSize) {
      const qsParts: string[] = [];
      const end: number = Math.min(missingUids.length, offset + uidChunkSize);
      for (let j = offset; j < end; j++) {
        qsParts.push('uids[]=' + String(missingUids[j]));
      }
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_LIVE_BASE + '/room/v1/Room/get_status_info_by_uids?' + qsParts.join('&'),
          undefined,
          { 'referer': 'https://live.bilibili.com/' }
        );
        if (!res.ok || res.raw === null) {
          continue;
        }
        const statusMap: Record<string, Object> | null = asObj(res.raw['data']);
        if (statusMap === null) {
          continue;
        }
        const keys: string[] = Object.keys(statusMap);
        for (let k = 0; k < keys.length; k++) {
          const obj: Record<string, Object> | null = asObj(statusMap[keys[k]]);
          if (obj === null) {
            continue;
          }
          const uid: number = asNum(obj['uid'], asNum(keys[k], 0));
          const realId: number = asNum(obj['room_id'], 0);
          const shortId: number = asNum(obj['short_id'], 0);
          if (uid <= 0 && realId <= 0) {
            continue;
          }
          const rawCover: string = asStr(obj['cover_from_user'] ?? obj['keyframe'] ?? obj['face']);
          const areaName: string = asStr(obj['area_v2_name'] ?? obj['area_name']);
          const brief: LiveRoomBrief = {
            roomId: realId,
            shortId: shortId > 0 ? shortId : undefined,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(rawCover, 480),
            ownerName: asStr(obj['uname']),
            ownerMid: uid,
            ownerFace: Format.imgUrl(asStr(obj['face']), 100),
            areaName: areaName,
            liveStatus: asNum(obj['live_status'], 0),
            online: asNum(obj['online'], 0)
          };
          if (uid > 0) {
            byUid.set(uid, brief);
          }
          if (realId > 0) {
            byRoomId.set(realId, brief);
          }
          if (shortId > 0) {
            byRoomId.set(shortId, brief);
          }
        }
      } catch (_e) {
      }
    }

    return {
      byRoomId: byRoomId,
      byUid: byUid
    };
  }

  static async fetchWatchLater(page: number = 1, ps: number = 24): Promise<VideoCardItem[]> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/v2/history/toview/web',
      { 'pn': String(page), 'ps': String(ps), 'viewed': '0', 'asc': 'false', 'need_split': 'true', 'web_location': '333.881' }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return [];
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const bvid: string = asStr(obj['bvid']);
      if (bvid === '') {
        continue;
      }
      const owner: Record<string, Object> | null = asObj(obj['owner']);
      const stat: Record<string, Object> | null = asObj(obj['stat']);
      const wlRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (wlRawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const wlIsCharge: boolean = wlRawCharge || ChargeContentLabel.getCachedVideoCharge(bvid);
      out.push({
        id: 'wl_' + bvid + '_' + i,
        bvid: bvid,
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
        pubdate: asNum(obj['add_at']),
        tname: asStr(obj['tname']),
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: asNum(obj['progress']),
        isChargeOnly: wlIsCharge ? true : undefined
      });
    }
    return out;
  }

  static async removeWatchLater(aid: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || aid <= 0) {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/toview/v2/dels',
      { 'csrf': csrf, 'resources': String(aid) }
    );
    return res.ok;
  }

  /**
   * 轻量拉取用户创建的全部收藏夹（可选传入视频 aid 作为 rid，由 B 站直接返回每个收藏夹的 fav_state），
   * 返回详细成功态与错误原因，避免网络波动被误判为空收藏夹或覆盖已收藏状态。
   */
  static async fetchFavFoldersDetailed(mid: number, rid: number = 0): Promise<FavFoldersResult> {
    const cleanMid: number = Math.floor(mid);
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return { ok: false, folders: [], message: '登录态缺少用户 ID，请重新登录' };
    }
    const params: Record<string, string> = { 'up_mid': String(cleanMid), 'type': '2' };
    const cleanRid: number = Math.floor(rid);
    if (Number.isFinite(cleanRid) && cleanRid > 0) {
      params['rid'] = String(cleanRid);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/folder/created/list-all',
      params
    );
    if (!res.ok || res.raw === null) {
      const msg: string = res.code === -101
        ? '登录状态已过期，请重新登录'
        : (res.message !== '' ? res.message : '收藏夹加载失败，请稍后重试');
      return { ok: false, folders: [], message: msg };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { ok: true, folders: [], message: '' };
    }
    const folders: FavFolderItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      folders.push({
        id: asNum(obj['id']),
        fid: asNum(obj['fid']),
        mid: asNum(obj['mid']),
        title: asStr(obj['title']),
        mediaCount: asNum(obj['media_count']),
        cover: '',
        intro: '',
        favState: cleanRid > 0 ? asNum(obj['fav_state']) : undefined
      });
    }
    return { ok: true, folders: folders, message: '' };
  }

  /**
   * 轻量拉取用户创建的全部收藏夹（可选传入视频 aid 作为 rid，由 B 站直接返回每个收藏夹的 fav_state）。
   */
  static async fetchFavFolders(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    const r: FavFoldersResult = await BiliUserApi.fetchFavFoldersDetailed(mid, rid);
    return r.folders;
  }

  /**
   * 批量分页拉取 /x/v3/fav/folder/created/list 获取收藏夹自带封面与简介，
   * 仅需 1~2 次请求即可覆盖几十个收藏夹，避免逐夹并发打 /resource/list 触发限流或超过数量上限。
   */
  private static async fetchFavFolderCreatedMetaMap(
    mid: number,
    targetCount: number
  ): Promise<Map<number, FavCreatedFolderMeta>> {
    const map: Map<number, FavCreatedFolderMeta> = new Map<number, FavCreatedFolderMeta>();
    const cleanMid: number = Math.floor(mid);
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return map;
    }
    const pageSize: number = 20;
    const maxPages: number = Math.min(25, Math.max(2, Math.ceil(Math.max(pageSize, targetCount) / pageSize) + 1));
    for (let pn = 1; pn <= maxPages; pn++) {
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v3/fav/folder/created/list',
        {
          'up_mid': String(cleanMid),
          'pn': String(pn),
          'ps': String(pageSize),
          'platform': 'web'
        }
      );
      if (!res.ok || res.raw === null) {
        break;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['list'] : undefined;
      if (!Array.isArray(list) || list.length === 0) {
        break;
      }
      for (let i = 0; i < list.length; i++) {
        const obj: Record<string, Object> | null = asObj(list[i] as Object);
        if (obj === null) {
          continue;
        }
        const id: number = asNum(obj['id']);
        if (id <= 0) {
          continue;
        }
        const cov: string = Format.imgUrl(asStr(obj['cover']), 480);
        const intro: string = asStr(obj['intro']);
        map.set(id, { cover: cov, intro: intro });
      }
      const hasMoreFlag: boolean = data !== null && data['has_more'] === true;
      const totalCnt: number = data !== null ? asNum(data['count']) : 0;
      if (!hasMoreFlag && (totalCnt <= 0 || pn * pageSize >= totalCnt) && list.length < pageSize) {
        break;
      }
      if (!hasMoreFlag && totalCnt > 0 && pn * pageSize >= totalCnt) {
        break;
      }
    }
    return map;
  }

  /**
   * 为缺少封面的非空收藏夹补全真实封面（不限 16 个）：
   * 1. 先通过 created/list 批量分页拿到大部分收藏夹自带封面；
   * 2. 对仍缺封面的非空收藏夹（如默认收藏夹）以受控 4 路并发拉取首个有效视频封面，杜绝并发风控漏图。
   */
  static async fillFavFolderCovers(
    folders: FavFolderItem[],
    maxCount: number = 0,
    midHint: number = 0
  ): Promise<FavFolderItem[]> {
    const out: FavFolderItem[] = [];
    for (let i = 0; i < folders.length; i++) {
      const src: FavFolderItem = folders[i];
      out.push({
        id: src.id,
        fid: src.fid,
        mid: src.mid,
        title: src.title,
        mediaCount: src.mediaCount,
        cover: src.cover,
        intro: src.intro,
        favState: src.favState
      });
    }
    const limit: number = maxCount > 0 ? Math.min(maxCount, out.length) : Math.min(200, out.length);
    let missingAny: boolean = false;
    for (let i = 0; i < limit; i++) {
      if (out[i].mediaCount > 0 && out[i].cover === '') {
        missingAny = true;
        break;
      }
    }
    if (!missingAny) {
      return out;
    }

    const effectiveMid: number = midHint > 0
      ? midHint
      : (out.length > 0 && out[0].mid > 0 ? out[0].mid : BiliHttp.cookieMid());
    if (effectiveMid > 0) {
      const bulkMap: Map<number, FavCreatedFolderMeta> = await BiliUserApi.fetchFavFolderCreatedMetaMap(effectiveMid, limit);
      for (let i = 0; i < limit; i++) {
        const f: FavFolderItem = out[i];
        const meta: FavCreatedFolderMeta | undefined = bulkMap.get(f.id);
        if (meta !== undefined) {
          if (f.cover === '' && meta.cover !== '') {
            f.cover = meta.cover;
          }
          if (f.intro === '' && meta.intro !== '') {
            f.intro = meta.intro;
          }
        }
      }
    }

    const needFallback: FavFolderItem[] = [];
    for (let i = 0; i < limit; i++) {
      if (out[i].mediaCount > 0 && out[i].cover === '') {
        needFallback.push(out[i]);
      }
    }
    if (needFallback.length > 0) {
      let cursor: number = 0;
      const workerCount: number = Math.min(4, needFallback.length);
      const workers: Array<Promise<void>> = [];
      for (let w = 0; w < workerCount; w++) {
        workers.push((async (): Promise<void> => {
          while (cursor < needFallback.length) {
            const idx: number = cursor;
            cursor += 1;
            const folder: FavFolderItem = needFallback[idx];
            const cov: string = await BiliUserApi.fetchFavFolderFirstCover(folder.id);
            if (cov !== '') {
              folder.cover = cov;
            }
          }
        })());
      }
      await Promise.all(workers);
    }
    return out;
  }

  /**
   * 获取用户创建的全部收藏夹，并为所有有内容的收藏夹补全真实封面。
   */
  static async fetchFavFoldersWithFirstCovers(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    const folders: FavFolderItem[] = await BiliUserApi.fetchFavFolders(mid, rid);
    if (folders.length === 0) {
      return [];
    }
    return await BiliUserApi.fillFavFolderCovers(folders, 0, mid);
  }

  private static async fetchFavFolderFirstCover(mediaId: number): Promise<string> {
    const reqParams: Record<string, string> = {
      'media_id': String(mediaId),
      'pn': '1',
      'ps': '5',
      'platform': 'web'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/resource/list',
      reqParams
    );
    if ((!res.ok || res.raw === null) && (res.code === -509 || res.statusCode === 412 || res.statusCode === 0)) {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => {
          resolve();
        }, 220);
      });
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v3/fav/resource/list',
        reqParams
      );
    }
    if (!res.ok || res.raw === null) {
      return '';
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return '';
    }
    const medias = data['medias'];
    let fallbackCover: string = '';
    if (Array.isArray(medias) && medias.length > 0) {
      for (let i = 0; i < medias.length; i++) {
        const item: Record<string, Object> | null = asObj(medias[i] as Object);
        if (item === null) {
          continue;
        }
        const cov: string = Format.imgUrl(asStr(item['cover']), 480);
        if (cov === '') {
          continue;
        }
        if (fallbackCover === '') {
          fallbackCover = cov;
        }
        const attr: number = asNum(item['attr'], 0);
        const title: string = asStr(item['title']);
        if (attr !== 9 && title !== '已失效视频') {
          return cov;
        }
      }
      if (fallbackCover !== '') {
        return fallbackCover;
      }
    }
    const info: Record<string, Object> | null = asObj(data['info']);
    return info !== null ? Format.imgUrl(asStr(info['cover']), 480) : '';
  }

  static async fetchFavFolderVideosPage(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime',
    ps: number = 40
  ): Promise<FavFolderPageResult> {
    const pageSize: number = Math.min(40, Math.max(20, ps));
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/resource/list',
      {
        'media_id': String(mediaId),
        'pn': String(page),
        'ps': String(pageSize),
        'keyword': keyword,
        'order': order !== '' ? order : 'mtime',
        'type': '0',
        'platform': 'web'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], hasMore: false, totalCount: 0 };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const info: Record<string, Object> | null = data !== null ? asObj(data['info']) : null;
    const totalCount: number = info !== null ? asNum(info['media_count']) : 0;
    const hasMoreFlag: boolean = data !== null && data['has_more'] === true;
    const medias = data !== null ? data['medias'] : undefined;
    if (!Array.isArray(medias)) {
      return { items: [], hasMore: false, totalCount: totalCount };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < medias.length; i++) {
      const obj: Record<string, Object> | null = asObj(medias[i] as Object);
      if (obj === null) {
        continue;
      }
      const bvid: string = asStr(obj['bvid']);
      const aid: number = asNum(obj['id']);
      if (bvid === '' && aid <= 0) {
        continue;
      }
      const upper: Record<string, Object> | null = asObj(obj['upper']);
      const cntInfo: Record<string, Object> | null = asObj(obj['cnt_info']);
      const ugc: Record<string, Object> | null = asObj(obj['ugc']);
      const favCid: number = ugc !== null ? asNum(ugc['first_cid']) : asNum(obj['cid']);
      const favRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (bvid !== '' && favRawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const favIsCharge: boolean = favRawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      out.push({
        id: 'fav_' + mediaId + '_' + (bvid !== '' ? bvid : String(aid)) + '_p' + page + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: favCid,
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['cover']), 480),
        ownerName: upper !== null ? asStr(upper['name']) : '',
        ownerMid: upper !== null ? asNum(upper['mid']) : 0,
        ownerFace: upper !== null ? Format.imgUrl(asStr(upper['face']), 100) : '',
        viewCount: cntInfo !== null ? asNum(cntInfo['play']) : 0,
        danmakuCount: cntInfo !== null ? asNum(cntInfo['danmaku']) : 0,
        likeCount: 0,
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['fav_time']),
        tname: '',
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isChargeOnly: favIsCharge ? true : undefined
      });
    }
    return {
      items: out,
      hasMore: hasMoreFlag || (medias.length >= pageSize && (totalCount <= 0 || page * pageSize < totalCount)),
      totalCount: totalCount
    };
  }

  static async fetchFavFolderVideos(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime'
  ): Promise<VideoCardItem[]> {
    const res: FavFolderPageResult = await BiliUserApi.fetchFavFolderVideosPage(mediaId, page, keyword, order, 40);
    return res.items;
  }

  static async fetchBangumiFollowsPage(
    mid: number,
    type: number = 1,
    page: number = 1,
    pageSize: number = 30
  ): Promise<BangumiFollowPageResult> {
    const cleanPage: number = Math.max(1, Math.floor(page));
    const cleanPs: number = Math.min(30, Math.max(15, Math.floor(pageSize)));
    if (mid <= 0) {
      return { items: [], total: 0, page: cleanPage, pageSize: cleanPs, hasMore: false, ok: false };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/space/bangumi/follow/list',
      {
        'type': String(type),
        'vmid': String(mid),
        'pn': String(cleanPage),
        'ps': String(cleanPs),
        'follow_status': '0'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], total: 0, page: cleanPage, pageSize: cleanPs, hasMore: false, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const total: number = data !== null ? Math.max(0, asNum(data['total'])) : 0;
    const serverPn: number = data !== null ? Math.max(1, asNum(data['pn'], cleanPage)) : cleanPage;
    const serverPs: number = data !== null ? Math.max(1, asNum(data['ps'], cleanPs)) : cleanPs;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], total: total, page: serverPn, pageSize: serverPs, hasMore: false, ok: true };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const sid: number = asNum(obj['season_id']);
      if (sid <= 0) {
        continue;
      }
      const newEp: Record<string, Object> | null = asObj(obj['new_ep']);
      const progressStr: string = asStr(obj['progress']).trim();
      const indexShow: string = newEp !== null ? asStr(newEp['index_show']).trim() : '';
      out.push({
        id: 'pgc_' + String(type) + '_' + String(sid),
        bvid: '',
        aid: sid,
        cid: 0,
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['cover']), 400),
        ownerName: progressStr !== '' ? progressStr : indexShow,
        ownerMid: 0,
        ownerFace: '',
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: 0,
        pubdate: 0,
        tname: asStr(obj['season_type_name']),
        badgeText: asStr(obj['badge']),
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isBangumi: true,
        seasonId: sid
      });
    }
    const hasMore: boolean = list.length > 0 && (
      total > 0 ? (serverPn * serverPs < total) : (list.length >= serverPs)
    );
    return {
      items: out,
      total: total,
      page: serverPn,
      pageSize: serverPs,
      hasMore: hasMore,
      ok: true
    };
  }

  static async fetchBangumiFollows(mid: number, type: number = 1, page: number = 1): Promise<VideoCardItem[]> {
    const res: BangumiFollowPageResult = await BiliUserApi.fetchBangumiFollowsPage(mid, type, page, 30);
    return res.items;
  }

  private static clearedUnreadMap: Map<string, ClearedUnreadEntry> = new Map<string, ClearedUnreadEntry>();
  private static clearedWhisperMap: Map<string, ClearedWhisperEntry> = new Map<string, ClearedWhisperEntry>();
  private static unreadClearEpochVal: number = 0;
  private static deletedFeedItemAtMs: Map<string, number> = new Map<string, number>();
  private static deletedWhisperSessionAtMs: Map<string, number> = new Map<string, number>();

  static unreadClearEpoch(): number {
    return BiliUserApi.unreadClearEpochVal;
  }

  /** 登录态变化或切换账号时清空本地未读防回弹保护记录 */
  static resetUnreadClearGuards(): void {
    BiliUserApi.clearedUnreadMap.clear();
    BiliUserApi.clearedWhisperMap.clear();
    BiliUserApi.deletedFeedItemAtMs.clear();
    BiliUserApi.deletedWhisperSessionAtMs.clear();
    BiliUserApi.unreadClearEpochVal += 1;
  }

  private static whisperClearedKey(talkerId: number, sessionType: number): string {
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    return String(Math.floor(talkerId)) + '_' + String(sType);
  }

  /** 记录某消息分类刚被本地标记已读，在服务端未读缓存延迟期间防止回弹，同时允许新消息增量立即生效 */
  static markMessageUnreadKindCleared(kind: string, prevCount: number = 0): void {
    if (kind === '') {
      return;
    }
    BiliUserApi.unreadClearEpochVal += 1;
    const prev: ClearedUnreadEntry | undefined = BiliUserApi.clearedUnreadMap.get(kind);
    const cleanPrev: number = Math.max(0, Math.floor(prevCount));
    const mergedCount: number = prev !== undefined && (Date.now() - prev.clearedAtMs) < 90000
      ? Math.max(prev.clearedCount, cleanPrev)
      : cleanPrev;
    BiliUserApi.clearedUnreadMap.set(kind, {
      clearedAtMs: Date.now(),
      clearedCount: mergedCount
    });
  }

  /** 记录某私信会话已读至指定序列号，结合 seqno 比对精准防回弹，收到新消息立即恢复红点 */
  static markWhisperTalkerCleared(talkerId: number, sessionType: number = 1, ackSeqno: string = ''): void {
    if (talkerId <= 0) {
      return;
    }
    BiliUserApi.unreadClearEpochVal += 1;
    const key: string = BiliUserApi.whisperClearedKey(talkerId, sessionType);
    const prev: ClearedWhisperEntry | undefined = BiliUserApi.clearedWhisperMap.get(key);
    const cleanSeq: string = ackSeqno.trim();
    const resolvedSeq: string = (cleanSeq !== '' && cleanSeq !== '0')
      ? cleanSeq
      : (prev !== undefined ? prev.ackSeqno : '');
    BiliUserApi.clearedWhisperMap.set(key, {
      clearedAtMs: Date.now(),
      ackSeqno: resolvedSeq
    });
  }

  /** 记录刚经服务端确认删除的消息通知，短时间内抵消 B 站主从同步延迟导致的列表回弹 */
  static markFeedItemDeleted(kind: string, rawId: string): void {
    const cleanId: string = rawId.trim();
    if (kind === '' || cleanId === '') {
      return;
    }
    BiliUserApi.deletedFeedItemAtMs.set(kind + ':' + cleanId, Date.now());
  }

  /** 记录刚经服务端确认删除的私信会话，短时间内抵消 B 站会话列表缓存回弹 */
  static markWhisperSessionDeleted(talkerId: number, sessionType: number = 1): void {
    if (talkerId <= 0) {
      return;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    BiliUserApi.deletedWhisperSessionAtMs.set(String(talkerId) + ':' + String(normType), Date.now());
  }

  private static isFeedItemRecentlyDeleted(kind: string, rawId: string): boolean {
    const cleanId: string = rawId.trim();
    if (kind === '' || cleanId === '') {
      return false;
    }
    const key: string = kind + ':' + cleanId;
    const ts: number | undefined = BiliUserApi.deletedFeedItemAtMs.get(key);
    if (ts === undefined) {
      return false;
    }
    if ((Date.now() - ts) < 20000) {
      return true;
    }
    BiliUserApi.deletedFeedItemAtMs.delete(key);
    return false;
  }

  private static isWhisperSessionRecentlyDeleted(talkerId: number, sessionType: number): boolean {
    if (talkerId <= 0) {
      return false;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const key: string = String(talkerId) + ':' + String(normType);
    const ts: number | undefined = BiliUserApi.deletedWhisperSessionAtMs.get(key);
    if (ts === undefined) {
      return false;
    }
    if ((Date.now() - ts) < 20000) {
      return true;
    }
    BiliUserApi.deletedWhisperSessionAtMs.delete(key);
    return false;
  }

  private static resolveWhisperSessionUnread(
    talkerId: number,
    sessionType: number,
    rawUnread: number,
    maxSeqno: string
  ): number {
    const cleanRaw: number = Math.max(0, Math.floor(rawUnread));
    const key: string = BiliUserApi.whisperClearedKey(talkerId, sessionType);
    const entry: ClearedWhisperEntry | undefined = BiliUserApi.clearedWhisperMap.get(key);
    if (entry === undefined) {
      return cleanRaw;
    }
    if (cleanRaw <= 0) {
      BiliUserApi.clearedWhisperMap.delete(key);
      return 0;
    }
    const ageMs: number = Date.now() - entry.clearedAtMs;
    const cleanMax: string = maxSeqno.trim();
    if (entry.ackSeqno !== '' && cleanMax !== '' && cleanMax !== '0') {
      if (cleanMax === entry.ackSeqno) {
        if (ageMs < 300000) {
          return 0;
        }
        BiliUserApi.clearedWhisperMap.delete(key);
        return cleanRaw;
      }
      // 会话最新 seqno 已推进，说明确有新消息到达，立即放行未读数
      BiliUserApi.clearedWhisperMap.delete(key);
      return cleanRaw;
    }
    if (ageMs < 90000) {
      return 0;
    }
    BiliUserApi.clearedWhisperMap.delete(key);
    return cleanRaw;
  }

  private static applyClearedUnreadGuard(kind: string, serverVal: number): number {
    const cleanRaw: number = Math.max(0, Math.floor(serverVal));
    const entry: ClearedUnreadEntry | undefined = BiliUserApi.clearedUnreadMap.get(kind);
    if (entry === undefined) {
      return cleanRaw;
    }
    if (cleanRaw <= 0) {
      // 服务端已确认清零，立即释放保护窗口，后续新消息可即时展示
      BiliUserApi.clearedUnreadMap.delete(kind);
      return 0;
    }
    const ageMs: number = Date.now() - entry.clearedAtMs;
    if (ageMs >= 90000) {
      BiliUserApi.clearedUnreadMap.delete(kind);
      return cleanRaw;
    }
    if (entry.clearedCount > 0 && cleanRaw > entry.clearedCount) {
      return cleanRaw - entry.clearedCount;
    }
    return 0;
  }

  /** 分分类拉取消息中心未读数（附带接口成功态，供消息中心红点与「全部已读」共用） */
  static async fetchMessageUnreadBreakdown(): Promise<MessageUnreadBreakdown> {
    if (!BiliHttp.hasLoginCookie()) {
      return {
        reply: 0,
        at: 0,
        like: 0,
        sysMsg: 0,
        whisper: 0,
        total: 0,
        feedOk: false,
        whisperOk: false
      };
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_API_BASE + '/x/msgfeed/unread',
        { 'build': '0', 'mobi_app': 'web', 'web_location': '333.1365' },
        { 'referer': 'https://message.bilibili.com/' }
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/single_unread',
        {
          'unread_type': '0',
          'show_unfollow_list': '1',
          'build': '0',
          'mobi_app': 'web',
          'web_location': '333.1365'
        },
        { 'referer': 'https://message.bilibili.com/' }
      )
    ]);
    let reply: number = 0;
    let at: number = 0;
    let like: number = 0;
    let sysMsg: number = 0;
    let feedOk: boolean = false;
    const feedRes: HttpJsonResult = reqs[0];
    if (feedRes.ok && feedRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(feedRes.raw['data']);
      if (data !== null) {
        feedOk = true;
        reply = Math.max(0, Math.floor(asNum(data['reply'], 0)));
        at = Math.max(0, Math.floor(asNum(data['at'], 0)));
        like = Math.max(0, Math.floor(asNum(data['like'], 0)));
        sysMsg = Math.max(0, Math.floor(asNum(data['sys_msg'], 0)));
      }
    }
    let whisper: number = 0;
    let whisperOk: boolean = false;
    const dmRes: HttpJsonResult = reqs[1];
    if (dmRes.ok && dmRes.raw !== null) {
      const dmData: Record<string, Object> | null = asObj(dmRes.raw['data']);
      if (dmData !== null) {
        whisperOk = true;
        whisper = Math.max(0, Math.floor(asNum(dmData['follow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['unfollow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['biz_msg_follow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['biz_msg_unfollow_unread'], 0)));
      }
    }
    if (feedOk) {
      reply = BiliUserApi.applyClearedUnreadGuard('reply', reply);
      at = BiliUserApi.applyClearedUnreadGuard('at', at);
      like = BiliUserApi.applyClearedUnreadGuard('like', like);
      sysMsg = BiliUserApi.applyClearedUnreadGuard('sys_msg', sysMsg);
    }
    if (whisperOk) {
      whisper = BiliUserApi.applyClearedUnreadGuard('whisper', whisper);
    }
    return {
      reply: reply,
      at: at,
      like: like,
      sysMsg: sysMsg,
      whisper: whisper,
      total: whisper + reply + at + like,
      feedOk: feedOk,
      whisperOk: whisperOk
    };
  }

  /** 分分类拉取消息中心未读数（私信 + 回复 + @我 + 点赞），与消息中心 4 个页签严格一一对应 */
  static async fetchMessageUnreadCounts(): Promise<MessageUnreadCounts> {
    const bd: MessageUnreadBreakdown = await BiliUserApi.fetchMessageUnreadBreakdown();
    return {
      whisper: bd.whisper,
      reply: bd.reply,
      at: bd.at,
      like: bd.like,
      sysMsg: bd.sysMsg,
      total: bd.total
    };
  }

  static async fetchMessageUnreadTotal(): Promise<number> {
    const counts: MessageUnreadCounts = await BiliUserApi.fetchMessageUnreadCounts();
    return counts.total;
  }

  static async fetchMessagesWithStatus(kind: string): Promise<MessageFeedFetchResult> {
    const path: string = kind === 'at'
      ? '/x/msgfeed/at'
      : (kind === 'like' ? '/x/msgfeed/like' : '/x/msgfeed/reply');
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + path,
      { 'platform': 'web', 'build': '0', 'mobi_app': 'web', 'web_location': '333.40164' },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (!res.ok || res.raw === null) {
      return { ok: false, items: [], lastViewAt: 0, latestCount: 0 };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return { ok: true, items: [], lastViewAt: 0, latestCount: 0 };
    }
    let lastViewAt: number = Math.max(0, Math.floor(asNum(data['last_view_at'], 0)));
    let latestCount: number = 0;
    const rawItems: Object[] = [];
    if (kind === 'like') {
      const seenLikeIds: Set<string> = new Set<string>();
      const appendLikeArr = (arr: Object | undefined): number => {
        if (!Array.isArray(arr)) {
          return 0;
        }
        let added: number = 0;
        for (let k = 0; k < arr.length; k++) {
          const o: Record<string, Object> | null = asObj(arr[k] as Object);
          if (o === null) {
            continue;
          }
          const oidStr: string = asStr(o['id']);
          if (oidStr !== '' && seenLikeIds.has(oidStr)) {
            continue;
          }
          if (oidStr !== '') {
            seenLikeIds.add(oidStr);
          }
          rawItems.push(arr[k] as Object);
          added += 1;
        }
        return added;
      };
      const latest: Record<string, Object> | null = asObj(data['latest']);
      if (latest !== null) {
        if (lastViewAt <= 0) {
          lastViewAt = Math.max(0, Math.floor(asNum(latest['last_view_at'], 0)));
        }
        latestCount = appendLikeArr(latest['items']);
      }
      const total: Record<string, Object> | null = asObj(data['total']);
      if (total !== null) {
        if (lastViewAt <= 0) {
          lastViewAt = Math.max(0, Math.floor(asNum(total['last_view_at'], 0)));
        }
        appendLikeArr(total['items']);
      }
    } else if (Array.isArray(data['items'])) {
      const listArr: Object[] = data['items'] as Object[];
      for (let k = 0; k < listArr.length; k++) {
        rawItems.push(listArr[k]);
      }
    }
    if (rawItems.length === 0) {
      return { ok: true, items: [], lastViewAt: lastViewAt, latestCount: latestCount };
    }
    const normId = (v: Object | undefined | null): string => {
      const s: string = asStr(v).trim();
      if (s === '' || s === '0' || s === 'null' || s === 'undefined') {
        return '';
      }
      return s;
    };
    const seenIds: Set<string> = new Set<string>();
    const out: MessageFeedItem[] = [];
    for (let i = 0; i < rawItems.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawItems[i]);
      if (obj === null) {
        continue;
      }
      const rawIdStr: string = asStr(obj['id']).trim();
      if (rawIdStr !== '' && BiliUserApi.isFeedItemRecentlyDeleted(kind, rawIdStr)) {
        continue;
      }
      const itemKey: string = kind + '_' + (rawIdStr !== '' ? rawIdStr : String(i));
      if (seenIds.has(itemKey)) {
        continue;
      }
      seenIds.add(itemKey);
      let user: Record<string, Object> | null = asObj(obj['user']);
      if (user === null && Array.isArray(obj['users']) && (obj['users'] as Object[]).length > 0) {
        user = asObj((obj['users'] as Object[])[0]);
      }
      const itemObj: Record<string, Object> | null = asObj(obj['item']);
      const uriStr: string = itemObj !== null ? asStr(itemObj['uri']).trim() : '';
      const nativeUriStr: string = itemObj !== null ? asStr(itemObj['native_uri']).trim() : '';
      let parsedBvid: string = itemObj !== null ? asStr(itemObj['bvid']).trim() : '';
      if (parsedBvid === '') {
        const bvMatch = (uriStr + ' ' + nativeUriStr).match(/BV1[0-9A-Za-z]{9}/);
        if (bvMatch !== null && bvMatch.length > 0) {
          parsedBvid = bvMatch[0];
        }
      }
      const sourceContent: string = itemObj !== null ? asStr(itemObj['source_content']).trim() : '';
      const itemTitle: string = itemObj !== null ? asStr(itemObj['title']).trim() : '';
      const targetReplyContent: string = itemObj !== null ? asStr(itemObj['target_reply_content']).trim() : '';
      const rootReplyContent: string = itemObj !== null ? asStr(itemObj['root_reply_content']).trim() : '';
      const businessStr: string = itemObj !== null ? asStr(itemObj['business']).trim() : '';
      const summaryText: string = sourceContent !== '' ? sourceContent : itemTitle;
      let quotedText: string = targetReplyContent !== '' ? targetReplyContent : rootReplyContent;
      if (quotedText === '' && sourceContent !== '' && itemTitle !== '' && itemTitle !== sourceContent) {
        quotedText = itemTitle;
      }
      out.push({
        id: itemKey,
        rawId: rawIdStr,
        kind: kind,
        userName: user !== null && asStr(user['nickname']).trim() !== '' ? asStr(user['nickname']) : '用户',
        userAvatar: user !== null ? Format.imgUrl(asStr(user['avatar']), 100) : '',
        userMid: user !== null ? asNum(user['mid']) : 0,
        summary: summaryText,
        targetTitle: itemTitle !== '' ? itemTitle : businessStr,
        targetCover: itemObj !== null ? Format.imgUrl(asStr(itemObj['image']), 240) : '',
        bvid: parsedBvid,
        timeSec: asNum(obj['reply_time'] ?? obj['at_time'] ?? obj['like_time']),
        itemType: itemObj !== null ? asStr(itemObj['type']).trim() : '',
        businessId: itemObj !== null ? Math.floor(asNum(itemObj['business_id'], 0)) : 0,
        business: businessStr,
        subjectId: itemObj !== null ? normId(itemObj['subject_id']) : '',
        rootId: itemObj !== null ? normId(itemObj['root_id'] ?? itemObj['pid']) : '',
        sourceId: itemObj !== null ? normId(itemObj['source_id']) : '',
        targetId: itemObj !== null ? normId(itemObj['target_id']) : '',
        itemId: itemObj !== null ? normId(itemObj['item_id']) : '',
        quotedContent: quotedText,
        uri: uriStr,
        nativeUri: nativeUriStr,
        likeCounts: Math.max(0, Math.floor(asNum(obj['counts'], 0))),
        isUnread: false
      });
    }
    return { ok: true, items: out, lastViewAt: lastViewAt, latestCount: latestCount };
  }

  static async fetchMessagesWithMeta(kind: string): Promise<MessageFeedPageResult> {
    const res: MessageFeedFetchResult = await BiliUserApi.fetchMessagesWithStatus(kind);
    return { items: res.items, lastViewAt: res.lastViewAt, latestCount: res.latestCount };
  }

  static async fetchMessages(kind: string): Promise<MessageFeedItem[]> {
    const res: MessageFeedFetchResult = await BiliUserApi.fetchMessagesWithStatus(kind);
    return res.items;
  }

  /** 将系统通知标记为已读（拉取最新系统通知游标并上报 update_cursor） */
  static async markSystemMessagesRead(): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    let latestCursor: string = '';
    const notifyRes: HttpJsonResult = await BiliHttp.getJson(
      'https://message.bilibili.com/x/sys-msg/query_notify_list',
      { 'page_size': '20', 'build': '0', 'mobi_app': 'web' },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (notifyRes.ok && notifyRes.raw !== null) {
      const rawData: Object | undefined = notifyRes.raw['data'];
      if (Array.isArray(rawData) && (rawData as Object[]).length > 0) {
        const first: Record<string, Object> | null = asObj((rawData as Object[])[0]);
        if (first !== null) {
          latestCursor = asStr(first['cursor']).trim();
        }
      } else {
        const dataObj: Record<string, Object> | null = asObj(rawData);
        if (dataObj !== null && Array.isArray(dataObj['system_notify_list'])) {
          const list: Object[] = dataObj['system_notify_list'] as Object[];
          if (list.length > 0) {
            const first: Record<string, Object> | null = asObj(list[0]);
            if (first !== null) {
              latestCursor = asStr(first['cursor'] ?? first['notify_cursor']).trim();
            }
          }
        }
      }
    }
    let userNotifyOk: boolean = false;
    if (latestCursor === '') {
      const userNotifyRes: HttpJsonResult = await BiliHttp.getJson(
        'https://message.bilibili.com/x/sys-msg/query_user_notify',
        { 'page_size': '20', 'build': '0', 'mobi_app': 'web' },
        { 'referer': 'https://message.bilibili.com/' },
        true
      );
      userNotifyOk = userNotifyRes.ok;
      if (userNotifyRes.ok && userNotifyRes.raw !== null) {
        const dataObj: Record<string, Object> | null = asObj(userNotifyRes.raw['data']);
        if (dataObj !== null && Array.isArray(dataObj['system_notify_list'])) {
          const list: Object[] = dataObj['system_notify_list'] as Object[];
          if (list.length > 0) {
            const first: Record<string, Object> | null = asObj(list[0]);
            if (first !== null) {
              latestCursor = asStr(first['cursor'] ?? first['notify_cursor']).trim();
            }
          }
        }
      }
    }
    if (latestCursor === '' || latestCursor === '0') {
      const ok: boolean = notifyRes.ok || userNotifyOk;
      if (ok) {
        BiliUserApi.markMessageUnreadKindCleared('sys_msg');
      }
      return ok;
    }
    const updRes: HttpJsonResult = await BiliHttp.getJson(
      'https://message.bilibili.com/x/sys-msg/update_cursor',
      {
        'csrf': csrf,
        'cursor': latestCursor,
        'has_up': '0',
        'build': '0',
        'mobi_app': 'web'
      },
      { 'referer': 'https://message.bilibili.com/' }
    );
    if (updRes.ok) {
      BiliUserApi.markMessageUnreadKindCleared('sys_msg');
    }
    return updRes.ok;
  }

  /** 删除消息中心单条通知（tp: 0=点赞, 1=回复, 2=@我） */
  static async deleteMessageFeed(kind: string, rawId: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const cleanId: string = rawId.trim();
    const tp: string = kind === 'like' ? '0' : (kind === 'reply' ? '1' : (kind === 'at' ? '2' : ''));
    if (csrf === '' || cleanId === '' || tp === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/msgfeed/del',
      {
        'tp': tp,
        'id': cleanId,
        'build': '0',
        'mobi_app': 'web',
        'csrf_token': csrf,
        'csrf': csrf
      },
      undefined,
      {
        'referer': 'https://message.bilibili.com/',
        'origin': 'https://message.bilibili.com'
      }
    );
    const confirmed: boolean = res.ok &&
      res.raw !== null &&
      typeof res.raw['code'] === 'number' &&
      (res.raw['code'] as number) === 0;
    if (confirmed) {
      BiliUserApi.markFeedItemDeleted(kind, cleanId);
    } else {
      DiagLog.record('MSG', 'del_feed fail kind=' + kind + ' http=' + String(res.statusCode) + ' code=' + String(res.code));
    }
    return confirmed;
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
    return {
      mid: cleanMid,
      fans: fans,
      videos: videos,
      following: following,
      hasFollowState: hasFollowState,
      name: name !== '' ? name : undefined,
      face: face !== '' ? face : undefined
    };
  }

  static async fetchUpSpaceInfo(mid: number): Promise<UpSpaceInfo | null> {
    if (mid <= 0) {
      return null;
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/space/wbi/acc/info',
      { 'mid': String(mid), 'platform': 'web', 'web_location': '1550101' }
    );
    const statRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/relation/stat',
      { 'vmid': String(mid) }
    );
    let d: Record<string, Object> | null = res.ok && res.raw !== null ? asObj(res.raw['data']) : null;
    const s: Record<string, Object> | null = statRes.ok && statRes.raw !== null ? asObj(statRes.raw['data']) : null;
    // Web 空间资料遇 412 风控时无缝切至 App 空间接口
    if (d === null) {
      const appRes: HttpJsonResult = await BiliHttp.getJson(
        'https://app.bilibili.com/x/v2/space',
        signBiliAppParams({ 'vmid': String(mid) }),
        { 'user-agent': BILI_APP_UA }
      );
      if (appRes.ok && appRes.raw !== null) {
        const ad: Record<string, Object> | null = asObj(appRes.raw['data']);
        const card: Record<string, Object> | null = ad !== null ? asObj(ad['card']) : null;
        if (card !== null) {
          const lvObj: Record<string, Object> | null = asObj(card['level_info']);
          const vipObj: Record<string, Object> | null = asObj(card['vip']);
          const vipLab: Record<string, Object> | null = vipObj !== null ? asObj(vipObj['label']) : null;
          const liveObj: Record<string, Object> | null = ad !== null ? asObj(ad['live']) : null;
          return {
            mid: mid,
            name: asStr(card['name']),
            face: Format.imgUrl(asStr(card['face']), 160),
            sign: asStr(card['sign']),
            level: lvObj !== null ? asNum(lvObj['current_level']) : 0,
            isFollowed: asNum(card['relation']) === 2 || asNum(card['relation']) === 6,
            following: s !== null ? asNum(s['following']) : asNum(card['attention']),
            follower: s !== null ? asNum(s['follower']) : asNum(card['fans']),
            vipLabel: vipLab !== null ? asStr(vipLab['text']) : '',
            liveStatus: liveObj !== null ? asNum(liveObj['liveStatus']) : 0,
            liveRoomId: liveObj !== null ? asNum(liveObj['roomid']) : 0,
            liveTitle: liveObj !== null ? Format.stripHtml(asStr(liveObj['title'])) : '',
            liveCover: liveObj !== null ? Format.imgUrl(asStr(liveObj['cover']), 480) : ''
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
    return {
      mid: mid,
      name: d !== null ? asStr(d['name']) : '',
      face: d !== null ? Format.imgUrl(asStr(d['face']), 160) : '',
      sign: d !== null ? asStr(d['sign']) : '',
      level: d !== null ? asNum(d['level']) : 0,
      isFollowed: d !== null && d['is_followed'] === true,
      following: s !== null ? asNum(s['following']) : 0,
      follower: s !== null ? asNum(s['follower']) : 0,
      vipLabel: vipLabel !== null ? asStr(vipLabel['text']) : '',
      liveStatus: liveRoom !== null ? asNum(liveRoom['liveStatus']) : 0,
      liveRoomId: liveRoom !== null ? asNum(liveRoom['roomid']) : 0,
      liveTitle: liveRoom !== null ? Format.stripHtml(asStr(liveRoom['title'])) : '',
      liveCover: liveRoom !== null ? Format.imgUrl(asStr(liveRoom['cover']), 480) : ''
    };
  }

  static async fetchUpVideos(
    mid: number,
    page: number = 1,
    order: string = 'pubdate',
    keyword: string = '',
    lastAid: number = 0
  ): Promise<VideoCardItem[]> {
    const res: UpVideosPage = await BiliUserApi.fetchUpVideosPage(mid, page, order, keyword, lastAid);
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
    const totalCount: number = ad !== null ? Math.max(0, Math.floor(asNum(ad['count'], 0))) : 0;
    const hasNextRaw: Object | undefined = ad !== null ? ad['has_next'] : undefined;
    const items = ad !== null ? ad['item'] : undefined;
    if (!Array.isArray(items) || items.length === 0) {
      return { items: [], hasMore: false, totalCount: totalCount, lastAid: lastAid, ok: true };
    }
    const kwLow: string = kw.toLowerCase();
    const out: VideoCardItem[] = [];
    let rawLastAid: number = lastAid;
    for (let i = 0; i < items.length; i++) {
      const obj: Record<string, Object> | null = asObj(items[i] as Object);
      if (obj === null) {
        continue;
      }
      const itemAid: number = asNum(obj['param']);
      if (itemAid > 0) {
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
    const hasMore: boolean = typeof hasNextRaw === 'boolean'
      ? (hasNextRaw as boolean)
      : (totalCount > 0 && page === 1 ? (items.length < totalCount) : (items.length >= 20));
    return {
      items: out,
      hasMore: hasMore,
      totalCount: totalCount,
      lastAid: rawLastAid,
      ok: true
    };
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
                const parsed: UpArticleItem | null = BiliUserApi.parseSpaceArticleObj(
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
                  const parsed: UpArticleItem | null = BiliUserApi.parseSpaceArticleObj(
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
                  const parsed: UpArticleItem | null = BiliUserApi.parseSpaceArticleObj(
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
        return await BiliUserApi.fetchUpCollectionsFromAppFallback(mid);
      }
      return { items: [], hasMore: false, totalCount: 0, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const listsObj: Record<string, Object> | null = data !== null ? asObj(data['items_lists']) : null;
    if (listsObj === null) {
      if (page === 1) {
        return await BiliUserApi.fetchUpCollectionsFromAppFallback(mid);
      }
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const pageObj: Record<string, Object> | null = asObj(listsObj['page']);
    const totalCount: number = pageObj !== null ? Math.max(0, Math.floor(asNum(pageObj['total'], 0))) : 0;
    const out: UpCollectionItem[] = [];
    const seen: Set<string> = new Set<string>();
    BiliUserApi.appendCollectionsFromListsObj(listsObj, mid, out, seen, false);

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
            addedSeries = BiliUserApi.appendCollectionsFromListsObj(hLists, mid, out, seen, true);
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
                addedSeries = BiliUserApi.appendCollectionsFromListsObj(tLists, mid, out, seen, true);
              }
            }
          }
        }
      }
    }

    const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * safePageSize < totalCount) : (out.length >= safePageSize));
    const finalTotal: number = totalCount > 0 ? Math.max(totalCount, out.length) : out.length;
    if (page === 1) {
      if (BiliUserApi.upCollectionsCache.size >= 30) {
        const firstKey = BiliUserApi.upCollectionsCache.keys().next();
        if (!firstKey.done) {
          BiliUserApi.upCollectionsCache.delete(firstKey.value);
        }
      }
      BiliUserApi.upCollectionsCache.set(mid, {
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
    const cached: UpCollectionsCacheEntry | undefined = BiliUserApi.upCollectionsCache.get(mid);
    if (cached !== undefined && (Date.now() - cached.ts) < 180000) {
      return {
        items: cached.items.slice(),
        hasMore: cached.hasMore,
        totalCount: cached.totalCount,
        ok: true
      };
    }
    return await BiliUserApi.fetchUpCollectionsPage(mid, 1, 20);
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

  /** 通用关系操作（act: 1=关注, 2=取消关注, 5=拉黑, 6=取消拉黑, 7=移除粉丝） */
  static async modifyRelationDetailed(fid: number, act: number): Promise<RelationActionResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || fid <= 0) {
      return { ok: false, message: csrf === '' ? '请先登录账号' : '无效用户' };
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/modify',
      {
        'fid': String(fid),
        'act': String(act),
        're_src': '11',
        'csrf': csrf
      },
      undefined,
      { 'referer': 'https://space.bilibili.com/' }
    );
    return {
      ok: res.ok,
      message: res.message !== '' ? res.message : (res.ok ? '' : '操作失败')
    };
  }

  static async modifyRelation(fid: number, follow: boolean): Promise<boolean> {
    const r: RelationActionResult = await BiliUserApi.modifyRelationDetailed(fid, follow ? 1 : 2);
    return r.ok;
  }

  /** 移除指定粉丝（act=7） */
  static async removeFollower(fid: number): Promise<RelationActionResult> {
    return await BiliUserApi.modifyRelationDetailed(fid, 7);
  }

  /** 发布纯文本动态（对齐 PiliPlus 发动态） */
  static async createTextDynamic(text: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = text.trim();
    if (csrf === '' || clean === '') {
      return false;
    }
    const payload: DynCreatePayload = {
      dyn_req: {
        content: {
          contents: [{ raw_text: clean, type: 1, biz_id: '' }]
        },
        scene: 1
      }
    };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/create/dyn',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/' }
    );
    return res.ok;
  }

  /** 转发动态（对齐 PiliPlus） */
  static async repostDynamic(origDynId: string, text: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || origDynId === '') {
      return false;
    }
    const clean: string = text.trim() !== '' ? text.trim() : '转发动态';
    const payload: DynRepostPayload = {
      dyn_req: {
        content: {
          contents: [{ raw_text: clean, type: 1, biz_id: '' }]
        },
        scene: 4
      },
      web_repost_src: { dyn_id_str: origDynId }
    };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/create/dyn',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/' }
    );
    return res.ok;
  }

  /**
   * 转发视频/番剧至 B 站动态（官方卡片样式，对齐 PiliPlus scene=5 + web_repost_src.revs_id）：
   * - 普通投稿视频：rid = aid, dynType = 8；
   * - 番剧/影视剧集：rid = epId, dynType = 4097（默认番剧）。
   */
  static async repostVideoToDynamic(rid: number, dynType: number, text: string): Promise<RepostVideoResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || rid <= 0) {
      return { ok: false, message: '请先登录 B 站账号', dynId: '' };
    }
    const clean: string = text.trim() !== '' ? text.trim() : '转发视频';
    const sec: number = Math.floor(Date.now() / 1000);
    const rand4: number = Math.floor(Math.random() * 9000) + 1000;
    const payload: DynVideoRepostPayload = {
      dyn_req: {
        content: {
          contents: [{ raw_text: clean, type: 1, biz_id: '' }]
        },
        scene: 5,
        upload_id: '0_' + String(sec) + '_' + String(rand4),
        meta: {
          app_meta: {
            from: 'create.dynamic.web',
            mobi_app: 'web'
          }
        }
      },
      web_repost_src: {
        revs_id: {
          dyn_type: dynType > 0 ? dynType : 8,
          rid: Math.floor(rid)
        }
      }
    };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/create/dyn',
      payload,
      {
        'platform': 'web',
        'csrf': csrf,
        'x-bili-device-req-json': '{"platform": "web", "device": "pc"}',
        'x-bili-web-req-json': '{"spm_id": "333.999"}'
      },
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (res.ok) {
      const dataObj: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      const dynId: string = dataObj !== null ? asStr(dataObj['dyn_id_str'] ?? dataObj['dyn_id']) : '';
      return { ok: true, message: '', dynId: dynId };
    }
    return {
      ok: false,
      message: res.message !== '' ? res.message : '转发失败，请稍后重试',
      dynId: ''
    };
  }

  /** 删除自己发布的动态 */
  static async deleteDynamic(dynId: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || dynId === '') {
      return false;
    }
    const payload: DynRemovePayload = { dyn_id_str: dynId };
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/operate/remove',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/' }
    );
    return res.ok;
  }

  /** 删除单条云端观看历史（支持 archive / live / pgc 等业务类型） */
  static async deleteHistoryItem(oid: number, business: string = 'archive'): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || oid <= 0) {
      return false;
    }
    const biz: string = business !== '' ? business : 'archive';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/delete',
      { 'kid': biz + '_' + String(oid), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 清空云端观看历史 */
  static async clearHistory(): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/clear',
      { 'csrf': csrf }
    );
    return res.ok;
  }

  /** 新建收藏夹（对齐 PiliPlus 收藏夹管理） */
  static async createFavFolder(title: string, intro: string = '', isPrivate: boolean = false): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = title.trim();
    if (csrf === '' || clean === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/folder/add',
      {
        'title': clean,
        'intro': intro.trim(),
        'privacy': isPrivate ? '1' : '0',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  /** 删除收藏夹 */
  static async deleteFavFolder(mediaId: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || mediaId <= 0) {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/folder/del',
      { 'media_ids': String(mediaId), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 从收藏夹移除视频 */
  static async removeFavResource(mediaId: number, aid: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || mediaId <= 0 || aid <= 0) {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/batch-del',
      { 'media_id': String(mediaId), 'resources': String(aid) + ':2', 'csrf': csrf }
    );
    return res.ok;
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
      out.push({
        mid: mid,
        uname: asStr(o['uname']),
        face: Format.imgUrl(asStr(o['face']), 120),
        sign: asStr(o['sign']),
        isFollowed: (mode === 'following' && isSelf) || attr === 2 || attr === 6,
        isMutual: isMutual
      });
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

  /** 拉取今日投币已获经验值（0 - 50，对齐 PiliNara 每日经验展示） */
  static async fetchTodayCoinExp(): Promise<number> {
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/coin/today/exp', {});
    if (!res.ok || res.raw === null) {
      return 0;
    }
    const d: Object | undefined = res.raw['data'];
    if (typeof d === 'number' && Number.isFinite(d)) {
      return Math.max(0, Math.min(50, Math.floor(d)));
    }
    return 0;
  }

  // ===================== Milestone 3: 直播弹幕 / 粉丝牌 =====================

  /** 发送直播间实时弹幕（支持自定义颜色与滚动/顶部模式） */
  static async sendLiveDanmaku(
    roomId: number,
    msg: string,
    color: number = 16777215,
    mode: number = 1
  ): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = msg.trim();
    if (csrf === '' || roomId <= 0 || clean === '') {
      return false;
    }
    const cleanMode: number = (mode === 4 || mode === 5) ? mode : 1;
    const cleanColor: number = Number.isFinite(color) && color >= 0 ? (Math.floor(color) & 0xffffff) : 16777215;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/msg/send',
      {
        'bubble': '0',
        'msg': clean,
        'color': String(cleanColor),
        'mode': String(cleanMode),
        'fontsize': '25',
        'rnd': String(Math.floor(Date.now() / 1000)),
        'roomid': String(roomId),
        'csrf': csrf,
        'csrf_token': csrf
      },
      undefined,
      { 'referer': 'https://live.bilibili.com/' + String(roomId) }
    );
    return res.ok;
  }

  /** 拉取直播间近期历史弹幕（进房即刻填充聊天流，避免空屏干等） */
  static async fetchLiveHistoryDanmaku(roomId: number): Promise<LiveDanmakuMsg[]> {
    if (roomId <= 0) {
      return [];
    }
    try {
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/dM/gethistory',
        { 'roomid': String(roomId) },
        { 'referer': 'https://live.bilibili.com/' + String(roomId) }
      );
      if (!res.ok || res.raw === null) {
        return [];
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      if (data === null) {
        return [];
      }
      const roomArr = data['room'];
      if (!Array.isArray(roomArr)) {
        return [];
      }
      const out: LiveDanmakuMsg[] = [];
      for (let i = 0; i < roomArr.length; i++) {
        const it: Record<string, Object> | null = asObj(roomArr[i] as Object);
        if (it === null) {
          continue;
        }
        const text: string = asStr(it['text']).trim();
        if (text === '') {
          continue;
        }
        const uname: string = asStr(it['nickname']) !== '' ? asStr(it['nickname']) : '观众';
        const uid: number = asNum(it['uid']);
        let medalLevel: number = 0;
        let medalName: string = '';
        const medalRaw = it['medal'];
        if (Array.isArray(medalRaw) && (medalRaw as Object[]).length >= 2) {
          const mArr: Object[] = medalRaw as Object[];
          medalLevel = asNum(mArr[0]);
          medalName = asStr(mArr[1]);
        }
        out.push({
          id: 'lhist_' + roomId + '_' + i + '_' + uid,
          uname: uname,
          uid: uid,
          content: text,
          colorHex: '#FFFFFF',
          medalName: medalName,
          medalLevel: medalLevel,
          timeSec: Math.floor(Date.now() / 1000),
          mode: 1,
          fontSize: 25
        });
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  /** 拉取我的直播粉丝牌列表 */
  static async fetchMyFansMedals(): Promise<FansMedalItem[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/app-ucenter/v1/fansMedal/panel',
      { 'page': '1', 'page_size': '50' }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return [];
    }
    const out: FansMedalItem[] = [];
    const lists: Array<Object | undefined> = [data['special_list'], data['list']];
    for (let li = 0; li < lists.length; li++) {
      const arr = lists[li];
      if (!Array.isArray(arr)) {
        continue;
      }
      for (let i = 0; i < arr.length; i++) {
        const o: Record<string, Object> | null = asObj(arr[i] as Object);
        if (o === null) {
          continue;
        }
        const m: Record<string, Object> | null = asObj(o['medal']);
        const anchor: Record<string, Object> | null = asObj(o['anchor_info']);
        if (m === null) {
          continue;
        }
        const decColor: number = asNum(m['medal_color_start'], 6126495);
        const hex: string = '#' + ('000000' + decColor.toString(16)).slice(-6).toUpperCase();
        out.push({
          medalId: asNum(m['medal_id']),
          medalName: asStr(m['medal_name']),
          level: asNum(m['level']),
          targetName: anchor !== null ? asStr(anchor['nick_name']) : '',
          targetUid: asNum(m['target_id']),
          isWearing: asNum(m['wearing_status']) === 1,
          colorHex: hex
        });
      }
    }
    return out;
  }

  /** 佩戴 / 卸下直播间粉丝勋章 */
  static async wearFansMedal(medalId: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const path: string = medalId > 0
      ? '/xlive/web-room/v1/fansMedal/wear'
      : '/xlive/web-room/v1/fansMedal/take_off';
    const form: Record<string, string> = medalId > 0
      ? { 'medal_id': String(medalId), 'csrf': csrf, 'csrf_token': csrf }
      : { 'csrf': csrf, 'csrf_token': csrf };
    const res: HttpJsonResult = await BiliHttp.postFormJson(BILI_LIVE_BASE + path, form);
    return res.ok;
  }

  // ===================== Milestone 3: 动态图片上传与图文动态发布 =====================

  /** 上传本地图片至 B 站 BFS 动态图床（对齐 PiliNara 图文发动态） */
  static async uploadDynamicImage(fileUri: string): Promise<UploadedDynPic | null> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || fileUri === '') {
      return null;
    }
    try {
      const f = fileIo.openSync(fileUri, fileIo.OpenMode.READ_ONLY);
      const st = fileIo.statSync(f.fd);
      const sz: number = Math.min(st.size, 15 * 1024 * 1024);
      const buf: ArrayBuffer = new ArrayBuffer(sz);
      const readLen: number = fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f.fd);
      if (readLen <= 0) {
        return null;
      }
      const bytes: Uint8Array = new Uint8Array(buf, 0, readLen);
      const lower: string = fileUri.toLowerCase();
      const isPng: boolean = lower.endsWith('.png');
      const isWebp: boolean = lower.endsWith('.webp');
      const isGif: boolean = lower.endsWith('.gif');
      const fileName: string = isPng ? 'upload.png' : (isWebp ? 'upload.webp' : (isGif ? 'upload.gif' : 'upload.jpg'));
      const mimeType: string = isPng ? 'image/png' : (isWebp ? 'image/webp' : (isGif ? 'image/gif' : 'image/jpeg'));
      const res: HttpJsonResult = await BiliHttp.postMultipartBytes(
        BILI_API_BASE + '/x/dynamic/feed/draw/upload_bfs',
        'file_up',
        fileName,
        mimeType,
        bytes,
        { 'biz': 'new_dyn', 'category': 'daily', 'csrf': csrf },
        { 'referer': 'https://t.bilibili.com/' }
      );
      if (!res.ok || res.raw === null) {
        return null;
      }
      const d: Record<string, Object> | null = asObj(res.raw['data']);
      if (d === null) {
        return null;
      }
      const imgUrl: string = asStr(d['image_url']);
      if (imgUrl === '') {
        return null;
      }
      const fallbackKb: number = Number((readLen / 1024).toFixed(2));
      const srvSize: number = asNum(d['img_size'], asNum(d['image_size'], fallbackKb));
      return {
        imgSrc: imgUrl,
        imgWidth: asNum(d['image_width'], 1080),
        imgHeight: asNum(d['image_height'], 1080),
        imgSize: srvSize > 0 ? srvSize : fallbackKb,
        localUri: fileUri
      };
    } catch (_e) {
      return null;
    }
  }

  /** 发布图文动态（支持纯文或带多张 BFS 已上传图片） */
  static async createRichDynamic(text: string, pics: UploadedDynPic[]): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = text.trim();
    if (csrf === '' || (clean === '' && pics.length === 0)) {
      return false;
    }
    const contentNodes: Array<Record<string, Object>> = [];
    if (clean !== '') {
      const node: Record<string, Object> = {};
      node['raw_text'] = clean;
      node['type'] = 1;
      node['biz_id'] = '';
      contentNodes.push(node);
    }
    const dynReq: Record<string, Object> = {};
    const contentObj: Record<string, Object> = {};
    contentObj['contents'] = contentNodes;
    dynReq['content'] = contentObj;
    dynReq['scene'] = pics.length > 0 ? 2 : 1;
    if (pics.length > 0) {
      const picArr: Array<Record<string, Object>> = [];
      for (let i = 0; i < pics.length; i++) {
        const po: Record<string, Object> = {};
        po['img_src'] = pics[i].imgSrc;
        po['img_width'] = pics[i].imgWidth;
        po['img_height'] = pics[i].imgHeight;
        po['img_size'] = Math.max(1, Math.round(pics[i].imgSize));
        picArr.push(po);
      }
      dynReq['pics'] = picArr;
    }
    const payload: Record<string, Object> = {};
    payload['dyn_req'] = dynReq;
    const res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/create/dyn',
      payload,
      { 'csrf': csrf },
      { 'referer': 'https://t.bilibili.com/' }
    );
    return res.ok;
  }

  // ===================== Milestone 3: 完整 B 站私信 IM =====================

  /** 拉取私信会话列表（合并主列表与未关注/系统业务会话，并与 single_unread 口径对齐，置顶/未读优先展示） */
  static async fetchWhisperSessionsResult(): Promise<WhisperSessionsResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: true, items: [] };
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '1',
          'group_fold': '1',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '1',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      )
    ]);
    const primaryRes: HttpJsonResult = reqs[0];
    const allRes: HttpJsonResult = reqs[1];
    if ((!primaryRes.ok || primaryRes.raw === null) && (!allRes.ok || allRes.raw === null)) {
      return { ok: false, items: [] };
    }
    const mergedMap: Map<string, WhisperSessionItem> = new Map<string, WhisperSessionItem>();
    const needInfoSet: Set<number> = new Set<number>();
    const needInfoMids: number[] = [];

    const ingestResponse = (res: HttpJsonResult, skipFanGroups: boolean): void => {
      if (!res.ok || res.raw === null) {
        return;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['session_list'] : undefined;
      if (!Array.isArray(list)) {
        return;
      }
      for (let i = 0; i < list.length; i++) {
        const o: Record<string, Object> | null = asObj(list[i] as Object);
        if (o === null) {
          continue;
        }
        const talkerId: number = asNum(o['talker_id']);
        if (talkerId <= 0) {
          continue;
        }
        const rawSessionType: number = Math.floor(asNum(o['session_type'], 1));
        const sessionType: number = rawSessionType > 0 ? rawSessionType : 1;
        // single_unread 不统计粉丝团群聊（session_type=2），避免将免打扰粉丝团未读混入主私信角标
        if (skipFanGroups && sessionType === 2) {
          continue;
        }
        if (BiliUserApi.isWhisperSessionRecentlyDeleted(talkerId, sessionType)) {
          continue;
        }
        const topTs: number = asNum(o['top_ts'], 0);
        const lastObj: Record<string, Object> | null = asObj(o['last_msg']);
        const rawMaxSeq: string = asStr(o['max_seqno']).trim();
        const lastMsgSeq: string = lastObj !== null ? asStr(lastObj['msg_seqno']).trim() : '';
        const maxSeqno: string = (rawMaxSeq !== '' && rawMaxSeq !== '0') ? rawMaxSeq : lastMsgSeq;
        const acc: Record<string, Object> | null = asObj(o['account_info']);
        let lastText: string = '';
        if (lastObj !== null) {
          const lastType: number = Math.floor(asNum(lastObj['msg_type'], 1));
          const rawC: string = asStr(lastObj['content']);
          const parsedLast: ParsedWhisperContent = parseWhisperMessageContent(lastType, rawC);
          lastText = parsedLast.summary;
        }
        let uname: string = acc !== null ? asStr(acc['name']).trim() : '';
        if (uname === '') {
          uname = asStr(o['group_name']).trim();
        }
        if (uname === '') {
          const sysType: number = Math.floor(asNum(o['system_msg_type'], 0));
          if (sysType === 7) {
            uname = 'UP主小助手';
          } else if (sysType === 8) {
            uname = '哔哩哔哩客服';
          }
        }
        let face: string = acc !== null ? Format.imgUrl(asStr(acc['pic_url']), 100) : '';
        if (face === '') {
          face = Format.imgUrl(asStr(o['group_cover']), 100);
        }
        if (uname === '' && sessionType === 1 && !needInfoSet.has(talkerId) && needInfoMids.length < 30) {
          needInfoSet.add(talkerId);
          needInfoMids.push(talkerId);
        }
        let tsSec: number = lastObj !== null ? asNum(lastObj['timestamp']) : asNum(o['session_ts']);
        if (tsSec > 1000000000000) {
          tsSec = Math.floor(tsSec / 1000000);
        }
        const rawUnread: number = Math.max(0, Math.floor(asNum(o['unread_count'], 0)));
        const resolvedUnread: number = BiliUserApi.resolveWhisperSessionUnread(talkerId, sessionType, rawUnread, maxSeqno);
        const key: string = String(talkerId) + '_' + String(sessionType);
        const existing: WhisperSessionItem | undefined = mergedMap.get(key);
        const candidate: WhisperSessionItem = {
          talkerId: talkerId,
          sessionType: sessionType,
          uname: uname !== '' ? uname : ('用户 ' + talkerId),
          face: face,
          lastMsg: lastText !== '' ? lastText : '[消息]',
          lastTimeSec: tsSec,
          unreadCount: resolvedUnread,
          topTs: topTs,
          maxSeqno: maxSeqno
        };
        if (existing === undefined) {
          mergedMap.set(key, candidate);
        } else {
          const betterName: string = existing.uname.startsWith('用户 ') && !candidate.uname.startsWith('用户 ')
            ? candidate.uname
            : existing.uname;
          const betterFace: string = existing.face === '' && candidate.face !== '' ? candidate.face : existing.face;
          const betterSeq: string = (existing.maxSeqno ?? '') === '' && maxSeqno !== ''
            ? maxSeqno
            : (existing.maxSeqno ?? '');
          mergedMap.set(key, {
            talkerId: existing.talkerId,
            sessionType: existing.sessionType,
            uname: betterName,
            face: betterFace,
            lastMsg: existing.lastMsg !== '[消息]' ? existing.lastMsg : candidate.lastMsg,
            lastTimeSec: Math.max(existing.lastTimeSec, candidate.lastTimeSec),
            unreadCount: Math.max(existing.unreadCount, candidate.unreadCount),
            topTs: Math.max(existing.topTs ?? 0, candidate.topTs ?? 0),
            maxSeqno: betterSeq
          });
        }
      }
    };

    ingestResponse(primaryRes, false);
    ingestResponse(allRes, true);

    const out: WhisperSessionItem[] = [];
    mergedMap.forEach((item: WhisperSessionItem) => {
      out.push(item);
    });

    // 批量补全缺少昵称/头像的私信对象卡片
    if (needInfoMids.length > 0) {
      const cardRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/pc-electron/v1/user/cards',
        { 'uids': needInfoMids.join(',') }
      );
      if (cardRes.ok && cardRes.raw !== null) {
        const cd: Record<string, Object> | null = asObj(cardRes.raw['data']);
        if (cd !== null) {
          for (let i = 0; i < out.length; i++) {
            const uo: Record<string, Object> | null = asObj(cd[String(out[i].talkerId)]);
            if (uo !== null) {
              const nm: string = asStr(uo['name']).trim();
              const fc: string = Format.imgUrl(asStr(uo['face']), 100);
              if (nm !== '') {
                out[i].uname = nm;
              }
              if (fc !== '') {
                out[i].face = fc;
              }
            }
          }
        }
      }
    }

    // 排序：置顶会话优先 -> 未读会话紧随其后（确保任何历史/未关注未读都在首屏醒目可见）-> 最近消息时间倒序
    out.sort((a: WhisperSessionItem, b: WhisperSessionItem) => {
      const aTop: number = a.topTs ?? 0;
      const bTop: number = b.topTs ?? 0;
      if (aTop > 0 && bTop <= 0) {
        return -1;
      }
      if (aTop <= 0 && bTop > 0) {
        return 1;
      }
      if (aTop > 0 && bTop > 0 && aTop !== bTop) {
        return bTop - aTop;
      }
      const aUnread: boolean = a.unreadCount > 0;
      const bUnread: boolean = b.unreadCount > 0;
      if (aUnread && !bUnread) {
        return -1;
      }
      if (!aUnread && bUnread) {
        return 1;
      }
      return b.lastTimeSec - a.lastTimeSec;
    });

    return { ok: true, items: out };
  }

  /** 拉取私信会话列表 */
  static async fetchWhisperSessions(): Promise<WhisperSessionItem[]> {
    const res: WhisperSessionsResult = await BiliUserApi.fetchWhisperSessionsResult();
    return res.items;
  }

  /** 拉取与指定用户的私信聊天记录（同时返回最新 maxSeqno 供精准已读回执） */
  static async fetchWhisperMessagesWithMeta(talkerId: number, sessionType: number = 1): Promise<WhisperMessagesFetchResult> {
    if (!BiliHttp.hasLoginCookie() || talkerId <= 0) {
      return { items: [], maxSeqno: '' };
    }
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_VC_BASE + '/svr_sync/v1/svr_sync/fetch_session_msgs',
      {
        'talker_id': String(talkerId),
        'session_type': String(sType),
        'size': '40',
        'sender_device_id': '1',
        'build': '0',
        'mobi_app': 'web'
      },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (!res.ok || res.raw === null) {
      return { items: [], maxSeqno: '' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    let maxSeqno: string = data !== null ? asStr(data['max_seqno']).trim() : '';
    if (maxSeqno === '0') {
      maxSeqno = '';
    }
    const list = data !== null ? data['messages'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], maxSeqno: maxSeqno };
    }
    const out: WhisperMessageItem[] = [];
    for (let i = list.length - 1; i >= 0; i--) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const msgSeq: string = asStr(o['msg_seqno']).trim();
      if (maxSeqno === '' && msgSeq !== '' && msgSeq !== '0') {
        maxSeqno = msgSeq;
      }
      const msgType: number = Math.floor(asNum(o['msg_type'], 1));
      const rawC: string = asStr(o['content']);
      const isRecalled: boolean = msgType === 5 || asNum(o['msg_status']) === 1;
      const parsedMsg: ParsedWhisperContent = isRecalled
        ? { text: '[已撤回消息]', summary: '[已撤回消息]' }
        : parseWhisperMessageContent(msgType, rawC);
      out.push({
        msgKey: asStr(o['msg_key']),
        senderUid: asNum(o['sender_uid']),
        receiverId: asNum(o['receiver_id']),
        content: parsedMsg.text !== '' ? parsedMsg.text : '[富媒体消息]',
        timestamp: asNum(o['timestamp']),
        msgType: msgType,
        recalled: isRecalled,
        card: parsedMsg.card
      });
    }
    if (list.length > 0 && maxSeqno === '') {
      const newestObj: Record<string, Object> | null = asObj(list[0] as Object);
      if (newestObj !== null) {
        const newestSeq: string = asStr(newestObj['msg_seqno']).trim();
        if (newestSeq !== '' && newestSeq !== '0') {
          maxSeqno = newestSeq;
        }
      }
    }
    return { items: out, maxSeqno: maxSeqno };
  }

  /** 拉取与指定用户的私信聊天记录 */
  static async fetchWhisperMessages(talkerId: number, sessionType: number = 1): Promise<WhisperMessageItem[]> {
    const res: WhisperMessagesFetchResult = await BiliUserApi.fetchWhisperMessagesWithMeta(talkerId, sessionType);
    return res.items;
  }

  private static makeDevId(): string {
    const hex: string = md5Hex('balabala_' + String(BiliHttp.cookieMid()) + '_' + BiliHttp.buvid3()).toUpperCase();
    return hex.substring(0, 8) + '-' + hex.substring(8, 12) + '-4' + hex.substring(13, 16) + '-8' + hex.substring(17, 20) + '-' + hex.substring(20, 32);
  }

  /** 发送私信文本消息 */
  static async sendWhisperMessage(receiverId: number, text: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const myMid: number = BiliHttp.cookieMid();
    const clean: string = text.trim();
    if (csrf === '' || myMid <= 0 || receiverId <= 0 || clean === '') {
      return false;
    }
    const contentPayload: Record<string, string> = {};
    contentPayload['content'] = clean;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/web_im/v1/web_im/send_msg',
      {
        'msg[sender_uid]': String(myMid),
        'msg[receiver_id]': String(receiverId),
        'msg[receiver_type]': '1',
        'msg[msg_type]': '1',
        'msg[msg_status]': '0',
        'msg[content]': JSON.stringify(contentPayload),
        'msg[timestamp]': String(Math.floor(Date.now() / 1000)),
        'msg[new_face_version]': '0',
        'msg[dev_id]': BiliUserApi.makeDevId(),
        'from_firework': '0',
        'build': '0',
        'mobi_app': 'web',
        'csrf_token': csrf,
        'csrf': csrf
      },
      undefined,
      { 'referer': 'https://message.bilibili.com/' }
    );
    return res.ok;
  }

  /** 发送私信视频卡片消息（msg_type=7，source=5 投稿视频 / 16 番剧，对齐官方 App 卡片分享效果） */
  static async sendWhisperVideoCard(
    receiverId: number,
    aid: number,
    bvid: string,
    title: string,
    cover: string,
    ownerName: string,
    ownerMid: number,
    extraText: string = '',
    isBangumi: boolean = false,
    epId: number = 0
  ): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const myMid: number = BiliHttp.cookieMid();
    const cardId: number = (isBangumi && epId > 0) ? Math.floor(epId) : Math.floor(aid);
    if (csrf === '' || myMid <= 0 || receiverId <= 0 || cardId <= 0) {
      return false;
    }
    const cleanTitle: string = title.trim() !== '' ? title.trim() : (bvid !== '' ? bvid : ('av' + String(cardId)));
    const targetUrl: string = (isBangumi && epId > 0)
      ? ('https://www.bilibili.com/bangumi/play/ep' + String(epId))
      : ('https://www.bilibili.com/video/' + (bvid !== '' ? bvid : ('av' + String(cardId))));
    const cardPayload: Record<string, Object> = {};
    cardPayload['id'] = cardId;
    cardPayload['title'] = cleanTitle;
    cardPayload['headline'] = cleanTitle;
    cardPayload['source'] = (isBangumi && epId > 0) ? 16 : 5;
    cardPayload['thumb'] = cover;
    if (bvid !== '') {
      cardPayload['bvid'] = bvid;
    }
    if (ownerName !== '') {
      cardPayload['author'] = ownerName;
    }
    if (ownerMid > 0) {
      cardPayload['author_id'] = String(Math.floor(ownerMid));
    }
    cardPayload['url'] = targetUrl;

    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/web_im/v1/web_im/send_msg',
      {
        'msg[sender_uid]': String(myMid),
        'msg[receiver_id]': String(receiverId),
        'msg[receiver_type]': '1',
        'msg[msg_type]': '7',
        'msg[msg_status]': '0',
        'msg[content]': JSON.stringify(cardPayload),
        'msg[timestamp]': String(Math.floor(Date.now() / 1000)),
        'msg[new_face_version]': '0',
        'msg[dev_id]': BiliUserApi.makeDevId(),
        'from_firework': '0',
        'build': '0',
        'mobi_app': 'web',
        'csrf_token': csrf,
        'csrf': csrf
      },
      undefined,
      { 'referer': 'https://message.bilibili.com/' }
    );
    if (!res.ok) {
      return false;
    }
    const cleanExtra: string = extraText.trim();
    if (cleanExtra !== '') {
      await BiliUserApi.sendWhisperMessage(receiverId, cleanExtra);
    }
    return true;
  }

  /** 撤回已发送的私信（msg_type=5） */
  static async recallWhisperMessage(receiverId: number, msgKey: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const myMid: number = BiliHttp.cookieMid();
    if (csrf === '' || myMid <= 0 || receiverId <= 0 || msgKey === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/web_im/v1/web_im/send_msg',
      {
        'msg[sender_uid]': String(myMid),
        'msg[receiver_id]': String(receiverId),
        'msg[receiver_type]': '1',
        'msg[msg_type]': '5',
        'msg[msg_status]': '0',
        'msg[content]': msgKey,
        'msg[timestamp]': String(Math.floor(Date.now() / 1000)),
        'msg[dev_id]': BiliUserApi.makeDevId(),
        'csrf_token': csrf,
        'csrf': csrf
      },
      undefined,
      { 'referer': 'https://message.bilibili.com/' }
    );
    return res.ok;
  }

  /** 移除私信会话（不删除云端历史聊天记录） */
  static async removeWhisperSession(talkerId: number, sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const msgHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    const rawParams: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(normType),
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    let signed: Record<string, string> = await BiliHttp.signWbiParams(rawParams);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
      signed,
      undefined,
      msgHeaders
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      signed = await BiliHttp.signWbiParams(rawParams);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
        signed,
        undefined,
        msgHeaders
      );
    }
    if (!res.ok && res.code !== -101) {
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
        rawParams,
        undefined,
        msgHeaders
      );
    }
    const confirmed: boolean = res.ok &&
      res.raw !== null &&
      typeof res.raw['code'] === 'number' &&
      (res.raw['code'] as number) === 0;
    if (confirmed) {
      BiliUserApi.markWhisperSessionDeleted(talkerId, normType);
      BiliUserApi.markWhisperTalkerCleared(talkerId, normType);
    } else {
      DiagLog.record('MSG', 'del_session fail stype=' + String(normType) + ' http=' + String(res.statusCode) + ' code=' + String(res.code));
    }
    return confirmed;
  }

  /** 设置或取消私信会话置顶（op_type: 0=置顶, 1=取消置顶） */
  static async setWhisperSessionTop(talkerId: number, isTop: boolean, sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const rawParams: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(sessionType > 0 ? sessionType : 1),
      'op_type': isTop ? '0' : '1',
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    let signed: Record<string, string> = await BiliHttp.signWbiParams(rawParams);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/set_top',
      signed,
      undefined,
      { 'referer': 'https://message.bilibili.com/' }
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      signed = await BiliHttp.signWbiParams(rawParams);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/set_top',
        signed,
        undefined,
        { 'referer': 'https://message.bilibili.com/' }
      );
    }
    return res.ok;
  }

  /** 轻量扫描全部未读私信会话（含折叠/未关注/系统通知/粉丝团，供「全部已读」批量清零使用） */
  static async fetchUnreadWhisperTargets(): Promise<UnreadWhisperTarget[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '0',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '2',
          'group_fold': '0',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      )
    ]);
    const targetMap: Map<string, UnreadWhisperTarget> = new Map<string, UnreadWhisperTarget>();
    for (let rIdx = 0; rIdx < reqs.length; rIdx++) {
      const res: HttpJsonResult = reqs[rIdx];
      if (!res.ok || res.raw === null) {
        continue;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['session_list'] : undefined;
      if (!Array.isArray(list)) {
        continue;
      }
      for (let i = 0; i < list.length; i++) {
        const o: Record<string, Object> | null = asObj(list[i] as Object);
        if (o === null) {
          continue;
        }
        const talkerId: number = asNum(o['talker_id']);
        const unread: number = Math.max(0, Math.floor(asNum(o['unread_count'])));
        if (talkerId <= 0 || unread <= 0) {
          continue;
        }
        const sTypeRaw: number = Math.floor(asNum(o['session_type'], 1));
        const sType: number = sTypeRaw > 0 ? sTypeRaw : 1;
        const lastObj: Record<string, Object> | null = asObj(o['last_msg']);
        const rawMaxSeq: string = asStr(o['max_seqno']).trim();
        const lastMsgSeq: string = lastObj !== null ? asStr(lastObj['msg_seqno']).trim() : '';
        const bestSeq: string = (rawMaxSeq !== '' && rawMaxSeq !== '0') ? rawMaxSeq : lastMsgSeq;
        const key: string = String(talkerId) + '_' + String(sType);
        const existing: UnreadWhisperTarget | undefined = targetMap.get(key);
        if (existing === undefined || (existing.maxSeqno === '' && bestSeq !== '')) {
          targetMap.set(key, {
            talkerId: talkerId,
            sessionType: sType,
            unreadCount: unread,
            maxSeqno: bestSeq
          });
        }
      }
    }
    const out: UnreadWhisperTarget[] = [];
    targetMap.forEach((v: UnreadWhisperTarget) => {
      out.push(v);
    });
    return out;
  }

  /** 将指定私信会话标记为已读 */
  static async ackWhisperSession(talkerId: number, ackSeqno: string = '', sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const form: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(sType),
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    const cleanSeq: string = ackSeqno.trim();
    if (cleanSeq !== '' && cleanSeq !== '0') {
      form['ack_seqno'] = cleanSeq;
    }
    const ackHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
      form,
      undefined,
      ackHeaders
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      const signed: Record<string, string> = await BiliHttp.signWbiParams(form);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
        signed,
        undefined,
        ackHeaders
      );
    }
    if (!res.ok) {
      const signedGet: Record<string, string> = await BiliHttp.signWbiParams(form);
      res = await BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
        signedGet,
        { 'referer': 'https://message.bilibili.com/' }
      );
    }
    if (res.ok) {
      BiliUserApi.markWhisperTalkerCleared(talkerId, sType, cleanSeq);
    }
    return res.ok;
  }

  // ===================== Milestone 3: 收藏夹编辑 / 批量移动与删除 =====================

  /** 编辑收藏夹名称、简介与私密状态 */
  static async editFavFolder(mediaId: number, title: string, intro: string, isPrivate: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = title.trim();
    if (csrf === '' || mediaId <= 0 || clean === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/folder/edit',
      {
        'media_id': String(mediaId),
        'title': clean,
        'intro': intro.trim(),
        'privacy': isPrivate ? '1' : '0',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  /** 批量移除收藏夹内的视频 */
  static async batchDeleteFavResources(mediaId: number, aids: number[]): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || mediaId <= 0 || aids.length === 0) {
      return false;
    }
    const parts: string[] = [];
    for (let i = 0; i < aids.length; i++) {
      parts.push(String(aids[i]) + ':2');
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/batch-del',
      { 'media_id': String(mediaId), 'resources': parts.join(','), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 批量移动或复制视频到另一个收藏夹 */
  static async batchMoveFavResources(
    srcMediaId: number,
    tarMediaId: number,
    aids: number[],
    copyOnly: boolean = false
  ): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const mid: number = BiliHttp.cookieMid();
    if (csrf === '' || srcMediaId <= 0 || tarMediaId <= 0 || aids.length === 0) {
      return false;
    }
    const parts: string[] = [];
    for (let i = 0; i < aids.length; i++) {
      parts.push(String(aids[i]) + ':2');
    }
    const path: string = copyOnly ? '/x/v3/fav/resource/copy' : '/x/v3/fav/resource/move';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + path,
      {
        'src_media_id': String(srcMediaId),
        'tar_media_id': String(tarMediaId),
        'mid': String(mid),
        'resources': parts.join(','),
        'platform': 'web',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  // ===================== Milestone 3: 关注分组 CRUD =====================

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
