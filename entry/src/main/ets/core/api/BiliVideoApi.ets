import { AiContentLabel, ContentNoticeInfo } from '../../common/AiContentLabel';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { CommentJumpExtractResult, extractCommentJumpMeta } from '../../common/CommentLinkHelper';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  AccountProfile,
  AiOutlinePart,
  AiOutlinePoint,
  AiSummaryItem,
  CommentItem,
  LivePlayInfo,
  LiveQualityOption,
  LiveStreamCandidate,
  PlayStreamBundle,
  SubtitleCue,
  SubtitleTrackMeta,
  UploadedDynPic,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoShotInfo,
  VideoStreamTrack,
  VideoViewPoint
} from '../../common/Types';

import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { bvToAv, md5Hex } from '../net/Md5';
import { NetUtil } from '../net/NetUtil';
import { AiCommentGuard } from '../filter/AiCommentGuard';
import { CommentFilterOutcome, HomeFilterEngine } from '../filter/HomeFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';
import { BiliAuthApi } from './BiliAuthApi';
import { BiliEmoteApi } from './BiliEmoteApi';

const VIDEO_APP_KEY: string = '1d8b6e7d45233436';
const VIDEO_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';
const VIDEO_APP_UA: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2';

export interface DealFavoriteResult {
  ok: boolean;
  code: number;
  message: string;
}

export interface VideoRelationState {
  like: boolean;
  coin: number;
  favorite: boolean;
  dislike: boolean;
  attention?: boolean;
  hasAttention?: boolean;
}

export interface BangumiUserStatus {
  ok: boolean;
  followed: boolean;
  login: boolean;
  followStatus: number;
}

export interface VideoActionResult {
  ok: boolean;
  code: number;
  message: string;
  liked?: boolean;
  alreadySynced?: boolean;
  usedFallback?: string;
}

export interface PlayerV2Meta {
  subtitles: SubtitleTrackMeta[];
  viewPoints: VideoViewPoint[];
  lastPlayTimeMs?: number;
  lastPlayCid?: number;
  is360?: boolean;
}

export interface CommentFetchMeta {
  ok: boolean;
  closed: boolean;
  errorCode: number;
  errorMsg: string;
  rawCount: number;
  filteredOutCount: number;
  hasMore: boolean;
  serverTotalCount: number;
}

export interface CommentThreadResult {
  ok: boolean;
  root: CommentItem | null;
  replies: CommentItem[];
  totalCount: number;
  hasMore: boolean;
  errorMsg: string;
}

export interface CommentDialogPage {
  items: CommentItem[];
  nextMinFloor: number;
  nextOffset: string;
  hasMore: boolean;
  totalMaxFloor: number;
}

export function resolveCommentDialogId(c: CommentItem, rootRpid: string): string {
  const dlg: string = (c.dialogRpid ?? '').trim();
  if (dlg !== '' && dlg !== '0') {
    return dlg;
  }
  const par: string = (c.parentRpid ?? '').trim();
  const cleanRoot: string = rootRpid.trim();
  if (par !== '' && par !== '0' && par !== cleanRoot) {
    return par;
  }
  return '';
}

export function canViewSubDialog(c: CommentItem, rootRpid: string, allSubs: CommentItem[]): boolean {
  const cleanRoot: string = rootRpid.trim();
  const dlg: string = resolveCommentDialogId(c, cleanRoot);
  if (dlg === '') {
    return false;
  }
  if (dlg !== c.rpid) {
    return true;
  }
  const par: string = (c.parentRpid ?? '').trim();
  if (par !== '' && par !== '0' && par !== cleanRoot) {
    return true;
  }
  if (c.replyCount > 0) {
    return true;
  }
  for (let i = 0; i < allSubs.length; i++) {
    const other: CommentItem = allSubs[i];
    if (other.rpid === c.rpid) {
      continue;
    }
    if ((other.dialogRpid ?? '') === c.rpid || (other.parentRpid ?? '') === c.rpid) {
      return true;
    }
  }
  return false;
}

interface CommentCursorState {
  source: string; // 'wbi_main' | 'wbi_cursor' | 'main' | 'legacy'
  nextOffset: string;
  nextCursor: number;
  isEnd: boolean;
  seenRpids: Set<string>;
  staleStreak: number;
  pageNum: number;
  deferredHotItems: CommentItem[];
}

interface HotScoredComment {
  item: CommentItem;
  score: number;
  index: number;
}

interface HotRankResult {
  items: CommentItem[];
  deferred: CommentItem[];
}

interface ReplyPaginationPayload {
  offset: string;
}

interface ParsedCommentPage {
  items: CommentItem[];
  detectedUpMid: number;
  serverTotal: number;
  rootCount: number;
  isEnd: boolean;
  nextOffset: string;
  nextCursor: number;
}

interface ReplyPicturePayload {
  img_src: string;
  img_width: number;
  img_height: number;
  img_size: number;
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

function normalizeMidStr(v: Object | undefined | null): string {
  if (typeof v === 'number' && Number.isFinite(v) && v > 0) {
    return String(Math.floor(v));
  }
  if (typeof v === 'string') {
    const clean: string = v.trim();
    if (/^\d+$/.test(clean) && clean !== '0') {
      return clean;
    }
  }
  return '';
}

function buildUpMidSet(
  upperObj: Record<string, Object> | null,
  fallbackUpMid: number = 0,
  extraUpMids?: number[]
): Set<string> {
  const out: Set<string> = new Set<string>();
  if (upperObj !== null) {
    const m1: string = normalizeMidStr(upperObj['mid_str']);
    if (m1 !== '') {
      out.add(m1);
    }
    const m2: string = normalizeMidStr(upperObj['mid']);
    if (m2 !== '') {
      out.add(m2);
    }
  }
  const fb: string = normalizeMidStr(fallbackUpMid);
  if (fb !== '') {
    out.add(fb);
  }
  if (extraUpMids !== undefined) {
    for (let i = 0; i < extraUpMids.length; i++) {
      const em: string = normalizeMidStr(extraUpMids[i]);
      if (em !== '') {
        out.add(em);
      }
    }
  }
  return out;
}

export function qualityLabelOf(qn: number): string {
  if (qn === 127) {
    return '8K 超高清';
  }
  if (qn === 126) {
    return '杜比视界';
  }
  if (qn === 125) {
    return 'HDR 真彩';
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
  if (qn === 74) {
    return '720P 60帧';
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
  if (qn === 30251) {
    return 'Hi-Res 音频';
  }
  if (qn === 30250) {
    return '杜比全景声';
  }
  if (qn === 30280) {
    return '192K 音频';
  }
  if (qn === 30232) {
    return '132K 音频';
  }
  if (qn === 30216) {
    return '64K 音频';
  }
  if (qn >= 30000) {
    return '纯音频';
  }
  return qn + 'P';
}

export function qualityBadgeText(qn: number): string {
  if (qn >= 30000) {
    return '音频';
  }
  if (qn === 127) {
    return '8K';
  }
  if (qn === 126) {
    return '杜比视界';
  }
  if (qn === 125) {
    return 'HDR';
  }
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 74) {
    return '720P60';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return qn + 'P';
}

export function isHdrQuality(qn: number): boolean {
  return qn === 125 || qn === 126;
}

export function isDolbyVisionQuality(qn: number): boolean {
  return qn === 126;
}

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

function isLiveOverseasOrSlowHost(url: string): boolean {
  if (NetUtil.isHostSlow(url)) {
    return true;
  }
  const host: string = NetUtil.extractHost(url);
  if (host === '') {
    return false;
  }
  return host.indexOf('akamaized.net') >= 0 || host.indexOf('mirrorakam') >= 0 ||
    host.indexOf('ov-gotcha') >= 0 || host.indexOf('-ov.') >= 0 ||
    host.startsWith('cn-hk-');
}

function liveHostRank(url: string): number {
  if (NetUtil.isHostBlacklisted(url)) {
    return 3;
  }
  const directCell: boolean = PrefsStore.settings().biliDirectTraffic && NetUtil.isCellular();
  if (directCell) {
    if (NetUtil.isDirectTrafficWhitelistHost(url)) {
      return NetUtil.isHostSlow(url) ? 1 : 0;
    }
    if (isLivePcdnHost(url) || isLiveOverseasOrSlowHost(url)) {
      return 2;
    }
    // 非 *.bilivideo.com 域名在定向流量模式下降权至白名单之后
    return 2;
  }
  if (isLivePcdnHost(url)) {
    return 2;
  }
  if (isLiveOverseasOrSlowHost(url)) {
    return 1;
  }
  return 0;
}

function sortLiveBucket(list: LiveStreamCandidate[]): LiveStreamCandidate[] {
  const clean: LiveStreamCandidate[] = [];
  const slow: LiveStreamCandidate[] = [];
  const pcdn: LiveStreamCandidate[] = [];
  const bad: LiveStreamCandidate[] = [];
  for (let i = 0; i < list.length; i++) {
    const rank: number = liveHostRank(list[i].url);
    if (rank === 0) {
      clean.push(list[i]);
    } else if (rank === 1) {
      slow.push(list[i]);
    } else if (rank === 2) {
      pcdn.push(list[i]);
    } else {
      bad.push(list[i]);
    }
  }
  return clean.concat(slow).concat(pcdn).concat(bad);
}

export function isDolbyVisionCodec(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  return low.startsWith('dvh1') || low.startsWith('dvhe') ||
    low.startsWith('dav1') || low.startsWith('dvav') || low.startsWith('dva1');
}

export function isDolbyVisionTrack(track: VideoStreamTrack): boolean {
  return isDolbyVisionQuality(track.id) || isDolbyVisionCodec(track.codecs);
}

export function isHdrCodec(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  if (isDolbyVisionCodec(low)) {
    return true;
  }
  if (low.startsWith('hev1.2.') || low.startsWith('hvc1.2.')) {
    return true;
  }
  if (low.startsWith('av01.')) {
    const parts: string[] = low.split('.');
    if (parts.length >= 4 && (parts[3] === '10' || parts[3] === '12')) {
      return true;
    }
  }
  return false;
}

export function isHdrTrack(track: VideoStreamTrack): boolean {
  return isHdrQuality(track.id) || isHdrCodec(track.codecs);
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

function parseCommentObj(
  raw: Record<string, Object>,
  oid: string,
  type: number,
  isTop: boolean,
  upMidSet: Set<string>
): CommentItem | null {
  const rpid: string = asStr(raw['rpid_str'] ?? raw['rpid']);
  if (rpid === '') {
    return null;
  }
  const member: Record<string, Object> | null = asObj(raw['member']);
  const memberMidStr: string = member !== null ? normalizeMidStr(member['mid']) : '';
  const rawMidStr: string = normalizeMidStr(raw['mid_str'] ?? raw['mid']);
  const commentMidStr: string = memberMidStr !== '' ? memberMidStr : rawMidStr;
  const memberMid: number = member !== null ? asNum(member['mid']) : 0;
  const commentMid: number = memberMid > 0 ? memberMid : asNum(raw['mid_str'] ?? raw['mid']);
  const contentObj: Record<string, Object> | null = asObj(raw['content']);
  BiliEmoteApi.registerFromReplyContent(contentObj);
  const levelInfo: Record<string, Object> | null = member !== null ? asObj(member['level_info']) : null;
  const replyCtrl: Record<string, Object> | null = asObj(raw['reply_control']);
  const upAction: Record<string, Object> | null = asObj(raw['up_action']);

  const jumpMeta: CommentJumpExtractResult = extractCommentJumpMeta(contentObj);
  const isGoods: boolean = jumpMeta.isGoods;
  const jumpLinks = jumpMeta.jumpLinks;

  const blockGoods: boolean = PrefsStore.settings().blockGoodsComment;
  const subs: CommentItem[] = [];
  const rawSubs = raw['replies'];
  if (Array.isArray(rawSubs)) {
    for (let i = 0; i < rawSubs.length && i < 3; i++) {
      const subObj: Record<string, Object> | null = asObj(rawSubs[i] as Object);
      if (subObj !== null) {
        const subParsed: CommentItem | null = parseCommentObj(subObj, oid, type, false, upMidSet);
        if (subParsed !== null && (!blockGoods || subParsed.isGoods !== true)) {
          subs.push(subParsed);
        }
      }
    }
  }

  const imgs: string[] = [];
  if (contentObj !== null) {
    const rawPics = contentObj['pictures'];
    if (Array.isArray(rawPics)) {
      for (let i = 0; i < rawPics.length && imgs.length < 9; i++) {
        const picObj: Record<string, Object> | null = asObj(rawPics[i] as Object);
        if (picObj !== null) {
          const src: string = asStr(picObj['img_src']);
          if (src !== '') {
            imgs.push(Format.imgUrl(src, 720));
          }
        }
      }
    }
  }

  let cardUpLiked: boolean = false;
  const cardLabels = raw['card_label'];
  if (Array.isArray(cardLabels)) {
    for (let i = 0; i < cardLabels.length; i++) {
      const lblObj: Record<string, Object> | null = asObj(cardLabels[i] as Object);
      if (lblObj !== null && asStr(lblObj['text_content']).indexOf('UP主觉得很赞') >= 0) {
        cardUpLiked = true;
        break;
      }
    }
  }

  const subEntryText: string = replyCtrl !== null ? asStr(replyCtrl['sub_reply_entry_text']) : '';
  const ctrlUpReply: boolean = replyCtrl !== null &&
    (replyCtrl['up_reply'] === true || asNum(replyCtrl['up_reply']) === 1 || subEntryText.indexOf('UP') >= 0);
  let subHasUpOwner: boolean = false;
  for (let i = 0; i < subs.length; i++) {
    if (subs[i].isUpOwner) {
      subHasUpOwner = true;
      break;
    }
  }
  const upLiked: boolean = (upAction !== null && (upAction['like'] === true || asNum(upAction['like']) === 1)) || cardUpLiked;
  const upReplied: boolean =
    (upAction !== null && (upAction['reply'] === true || asNum(upAction['reply']) === 1)) ||
    ctrlUpReply ||
    subHasUpOwner;
  const isUpOwner: boolean = commentMidStr !== '' && upMidSet.has(commentMidStr);
  const isTopEffective: boolean = isTop || (replyCtrl !== null && replyCtrl['is_up_top'] === true);
  const sign: string = member !== null ? asStr(member['sign']) : '';
  const vipObj: Record<string, Object> | null = member !== null ? asObj(member['vip']) : null;
  const vipStatus: number = vipObj !== null ? asNum(vipObj['vipStatus'] ?? vipObj['vip_status'], 0) : 0;
  const officialObj: Record<string, Object> | null = member !== null ? asObj(member['official_verify']) : null;
  let officialVerify: number = -1;
  if (officialObj !== null &&
    officialObj['type'] !== undefined &&
    officialObj['type'] !== null &&
    officialObj['type'] !== '') {
    officialVerify = asNum(officialObj['type'], -1);
  }

  const rawRootRpid: string = asStr(raw['root_str'] ?? raw['root']).trim();
  const rawParentRpid: string = asStr(raw['parent_str'] ?? raw['parent']).trim();
  const rawDialogRpid: string = asStr(raw['dialog_str'] ?? raw['dialog']).trim();
  const rootRpid: string = (rawRootRpid !== '' && rawRootRpid !== '0') ? rawRootRpid : '';
  const parentRpid: string = (rawParentRpid !== '' && rawParentRpid !== '0') ? rawParentRpid : '';
  const dialogRpid: string = (rawDialogRpid !== '' && rawDialogRpid !== '0') ? rawDialogRpid : '';

  return {
    rpid: rpid,
    oid: oid,
    type: type,
    mid: commentMid,
    uname: member !== null ? asStr(member['uname']) : '用户',
    avatar: member !== null ? Format.avatarUrl(asStr(member['avatar']), 96) : '',
    level: levelInfo !== null ? asNum(levelInfo['current_level']) : 0,
    content: contentObj !== null ? asStr(contentObj['message']) : '',
    likeCount: asNum(raw['like']),
    replyCount: asNum(raw['rcount']),
    isLiked: asNum(raw['action']) === 1,
    isDisliked: asNum(raw['action']) === 2,
    ctime: asNum(raw['ctime']),
    location: replyCtrl !== null ? asStr(replyCtrl['location']) : '',
    isTop: isTopEffective,
    isUpOwner: isUpOwner,
    subReplies: subs,
    isGoods: isGoods,
    images: imgs,
    jumpLinks: jumpLinks.length > 0 ? jumpLinks : undefined,
    upLiked: upLiked,
    upReplied: upReplied,
    sign: sign,
    vipStatus: vipStatus,
    officialVerify: officialVerify,
    rootRpid: rootRpid !== '' ? rootRpid : undefined,
    parentRpid: parentRpid !== '' ? parentRpid : undefined,
    dialogRpid: dialogRpid !== '' ? dialogRpid : undefined
  };
}

function normalizeReplyOid(oid: string): string {
  const clean: string = oid.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('BV1') || clean.startsWith('bv1')) {
    const av: number = bvToAv('BV1' + clean.slice(3));
    return av > 0 ? String(av) : '';
  }
  return clean;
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
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/wbi/view',
      params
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
    const seasonEps: VideoSeasonEpisode[] = [];
    const ugcSeason: Record<string, Object> | null = asObj(d['ugc_season']);
    if (ugcSeason !== null) {
      seasonId = asNum(ugcSeason['id']);
      seasonTitle = asStr(ugcSeason['title']);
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

    const staffMids: number[] = [];
    const rawStaff = d['staff'];
    if (Array.isArray(rawStaff)) {
      for (let i = 0; i < rawStaff.length; i++) {
        const stObj: Record<string, Object> | null = asObj(rawStaff[i] as Object);
        if (stObj !== null) {
          const smid: number = asNum(stObj['mid']);
          if (smid > 0 && staffMids.indexOf(smid) < 0) {
            staffMids.push(smid);
          }
        }
      }
    }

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
      const bgmDetail: VideoDetailModel | null = await BiliVideoApi.fetchBangumiDetail(redirectSeasonId, redirectEpId);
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

    return {
      bvid: detailBvid,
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
      pages: pages,
      width: dimW,
      height: dimH,
      rotate: dimRotate,
      seasonId: finalSeasonId,
      seasonTitle: finalSeasonTitle,
      seasonEpisodes: finalSeasonEps,
      isBangumi: isBangumiVideo ? true : undefined,
      epId: resolvedEpId > 0 ? resolvedEpId : undefined,
      bangumiFollowed: resolvedBangumiFollowed,
      redirectUrl: redirectUrl !== '' ? redirectUrl : undefined,
      staffMids: staffMids,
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

  static async fetchPlayUrl(bvid: string, cid: number, qn: number = 80): Promise<PlayStreamBundle | null> {
    const reqParams: Record<string, string> = {
      'bvid': bvid,
      'cid': String(cid),
      'qn': String(qn),
      'fnval': '4048',
      'fnver': '0',
      'fourk': '1',
      'web_location': '1315873'
    };
    if (!BiliHttp.hasLoginCookie() && PrefsStore.settings().guest1080p) {
      reqParams['try_look'] = '1';
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      reqParams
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

    // 若 DASH 与 durl 同时为空，回退请求一次 MP4 (fnval=1) 兜底确保一定能播
    if (dashVideos.length === 0 && durlUrl === '') {
      durlUrl = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, qn);
    }

    const rawTimelength: number = asNum(d['timelength']);
    const dashDurSec: number = dash !== null ? asNum(dash['duration']) : 0;
    const resolvedDurationMs: number = rawTimelength > 0 ? rawTimelength : (dashDurSec > 0 ? dashDurSec * 1000 : 0);

    return {
      quality: asNum(d['quality'], qn),
      acceptQuality: acceptQ,
      acceptDescription: acceptDesc,
      durationMs: resolvedDurationMs,
      dashVideos: dashVideos,
      dashAudios: dashAudios,
      durlFallbackUrl: durlUrl
    };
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
      const out: string[] = [];
      const directCell: boolean = cfgCdn.biliDirectTraffic && NetUtil.isCellular();
      if (directCell) {
        // 蜂窝定向流量模式严格保留白名单免流节点优先级，不将可能为 PCDN 的 primary 插到官方节点前面
        for (let i = 0; i < ordered.length && out.length < 6; i++) {
          if (out.indexOf(ordered[i]) < 0) {
            out.push(ordered[i]);
          }
        }
      } else {
        if (ordered.length > 0) {
          out.push(ordered[0]);
        }
        if (out.indexOf(primary) < 0) {
          out.push(primary);
        }
        for (let i = 0; i < backups.length && out.length < 4; i++) {
          if (out.indexOf(backups[i]) < 0) {
            out.push(backups[i]);
          }
        }
        for (let i = 0; i < ordered.length && out.length < 6; i++) {
          if (out.indexOf(ordered[i]) < 0) {
            out.push(ordered[i]);
          }
        }
      }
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
    const stdRes: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/playurl',
      stdParams
    );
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
    const out: string[] = [];
    const directCell: boolean = cfgCdn.biliDirectTraffic && NetUtil.isCellular();
    if (directCell) {
      // 蜂窝定向流量模式严格保留白名单免流节点优先级，不将可能为 PCDN 的 primary 插到官方节点前面
      for (let i = 0; i < ordered.length && out.length < 6; i++) {
        if (out.indexOf(ordered[i]) < 0) {
          out.push(ordered[i]);
        }
      }
    } else {
      if (ordered.length > 0) {
        out.push(ordered[0]);
      }
      if (out.indexOf(primary) < 0) {
        out.push(primary);
      }
      for (let i = 0; i < backups.length && out.length < 4; i++) {
        if (out.indexOf(backups[i]) < 0) {
          out.push(backups[i]);
        }
      }
      for (let i = 0; i < ordered.length && out.length < 6; i++) {
        if (out.indexOf(ordered[i]) < 0) {
          out.push(ordered[i]);
        }
      }
    }
    return { urls: out, sizeBytes: sizeBytes };
  }

  /**
   * 直播间多协议/多 CDN 候选流信息：
   * - 携带 live.bilibili.com Referer/Origin 与 buvid，避免风控空流与 403；
   * - 校验 live_status，精准区分未开播 / 轮播 / 流不可用；
   * - 优先 AVC (H.264) 并按「HLS fMP4 -> HTTP-FLV -> HLS TS」跨协议交错排序备用主机：
   *   HLS fMP4 与点播 DASH 同属 ISOBMFF 分片硬解管线，在鸿蒙 HiStreamer 上无 HTTP-FLV 的高频解封装停顿抖动且支持按片重试，
   *   同时保留 HTTP-FLV 与 HLS TS 作为秒级跨协议故障转移备选。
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

    // 第一轮跨协议交错：主 HLS-fMP4 -> 主 HTTP-FLV -> 主 HLS-TS；优先走与点播同源的 fMP4 分片硬解管线规避 FLV 解封装抖动，异常 1 跳即切换协议
    const primaryBuckets: LiveStreamCandidate[][] = [sFmp4Avc, sFlvAvc, sTsAvc];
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
    const hevcBuckets: LiveStreamCandidate[][] = [sFlvHevc, sFmp4Hevc, sTsHevc, sOther];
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
        if (liveHostRank(ordered[i].url) <= 1) {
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
    const urls: string[] = await BiliVideoApi.fetchLiveCastUrls(roomId, qn, preferHls);
    return urls.length > 0 ? urls[0] : '';
  }

  /** 直播间投屏多候选流列表（优先 HLS TS m3u8，兼容标准 DLNA / Cast+，保留其余候选作故障转移） */
  static async fetchLiveCastUrls(roomId: number, qn: number = 150, preferHls: boolean = true): Promise<string[]> {
    const info: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(roomId, qn);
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

  private static buildWebVideoHeaders(bvid: string): Record<string, string> {
    const cleanBv: string = bvid.trim();
    return {
      'origin': 'https://www.bilibili.com',
      'referer': cleanBv !== '' ? ('https://www.bilibili.com/video/' + cleanBv + '/') : 'https://www.bilibili.com/'
    };
  }

  private static resolveVideoAid(bvid: string, aid: number = 0): number {
    const cleanAid: number = Math.floor(aid);
    if (Number.isFinite(cleanAid) && cleanAid > 0) {
      return cleanAid;
    }
    const cleanBv: string = bvid.trim();
    if (cleanBv !== '') {
      const av: number = bvToAv(cleanBv);
      if (Number.isFinite(av) && av > 0) {
        return Math.floor(av);
      }
    }
    return 0;
  }

  private static signAppVideoParams(params: Record<string, string>): Record<string, string> {
    const out: Record<string, string> = {};
    const ks: string[] = Object.keys(params);
    for (let i = 0; i < ks.length; i++) {
      out[ks[i]] = params[ks[i]];
    }
    out['appkey'] = VIDEO_APP_KEY;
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
    out['sign'] = md5Hex(parts.join('&') + VIDEO_APP_SEC);
    return out;
  }

  private static buildAppVideoHeaders(accessKey: string, mid: number): Record<string, string> {
    const headers: Record<string, string> = {
      '__no_cookie__': '1',
      'user-agent': VIDEO_APP_UA,
      'buvid': BiliHttp.appBuvid(),
      'env': 'prod',
      'app-key': 'android64',
      'x-bili-aurora-zone': 'sh001'
    };
    if (accessKey !== '' && mid > 0) {
      headers['x-bili-mid'] = String(Math.floor(mid));
      const eid: string = BiliHttp.auroraEid(mid);
      if (eid !== '') {
        headers['x-bili-aurora-eid'] = eid;
      }
    }
    return headers;
  }

  private static delayActionMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static isTransientActionFailure(res: HttpJsonResult): boolean {
    return res.statusCode === 0 || res.statusCode >= 500;
  }

  private static mapActionErrorMessage(res: HttpJsonResult | null, actionLabel: string): string {
    if (res === null) {
      return actionLabel + '失败，请稍后重试';
    }
    if (res.code === -101) {
      return '登录状态已过期，请重新登录';
    }
    if (res.code === -111) {
      return '登录校验失效，请重新登录';
    }
    if (res.code === -352 || res.code === -412 || res.statusCode === 412) {
      return actionLabel + '触发风控校验，请稍后重试';
    }
    if (res.code === -509) {
      return '操作太频繁，请稍后再试';
    }
    if (res.code === 10003) {
      return '当前稿件不存在或暂不可操作';
    }
    if (res.code === 34005) {
      return '该视频已投满硬币';
    }
    if (res.code === -104) {
      return '硬币余额不足';
    }
    if (res.code === 34004) {
      return '投币间隔太短，请稍后再试';
    }
    if (res.code === 65006) {
      return '你已赞过该视频';
    }
    if (res.code === 65004) {
      return '尚未点赞该视频';
    }
    if (res.statusCode === 0) {
      return '网络异常，请检查网络后重试';
    }
    return res.message !== '' ? res.message : (actionLabel + '失败，请稍后重试');
  }

  /** 查询当前登录账号对指定视频的赞/币/藏/踩实时关系态，避免本地初始 false 与服务端脱节撞 65006 */
  static async fetchVideoRelation(bvid: string, aid: number = 0): Promise<VideoRelationState | null> {
    if (!BiliHttp.hasLoginCookie()) {
      return null;
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return null;
    }
    await BiliHttp.ensureBuvid();
    const params: Record<string, string> = cleanBv !== '' ? { 'bvid': cleanBv } : { 'aid': String(cleanAid) };
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/archive/relation',
      params,
      BiliVideoApi.buildWebVideoHeaders(cleanBv)
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return null;
    }
    const hasAttention: boolean = data['attention'] !== undefined && data['attention'] !== null;
    return {
      like: data['like'] === true || asNum(data['like']) === 1,
      coin: Math.max(0, Math.floor(asNum(data['coin']))),
      favorite: data['favorite'] === true || asNum(data['favorite']) === 1,
      dislike: data['dislike'] === true || asNum(data['dislike']) === 1,
      attention: data['attention'] === true || asNum(data['attention']) === 1,
      hasAttention: hasAttention
    };
  }

  /** App 端视频点赞兜底（/x/v2/view/like：like=0 为点赞、like=1 为取消赞），仅在 Web 触发风控或缺少 csrf 时自动启用 */
  private static async tryAppLikeVideo(aid: number, like: boolean): Promise<HttpJsonResult | null> {
    if (aid <= 0 || !BiliHttp.hasLoginCookie()) {
      return null;
    }
    const accessKey: string = await BiliAuthApi.ensureAppAccessKey();
    if (accessKey === '') {
      return null;
    }
    const mid: number = await BiliAuthApi.resolveLoggedInMid();
    const form: Record<string, string> = BiliVideoApi.signAppVideoParams({
      'access_key': accessKey,
      'aid': String(aid),
      'like': like ? '0' : '1',
      'dislike': '0'
    });
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      'https://app.bilibili.com/x/v2/view/like',
      form,
      undefined,
      BiliVideoApi.buildAppVideoHeaders(accessKey, mid)
    );
    if (res.code === -101 || res.code === -2) {
      BiliAuthApi.invalidateAppAccessKey('view_like_' + String(res.code));
    }
    return res;
  }

  /** 视频点赞 / 取消点赞（Web 优先 + 反风控头 + 65006/65004 幂等自愈 + Web 风控/缺 csrf 自动回退 App 端） */
  static async likeVideoDetailed(bvid: string, like: boolean, aid: number = 0): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再点赞' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法点赞' };
    }
    await BiliHttp.ensureBuvid();
    const csrf: string = BiliHttp.csrfToken();
    const webHeaders: Record<string, string> = BiliVideoApi.buildWebVideoHeaders(cleanBv);

    let webRes: HttpJsonResult | null = null;
    if (csrf !== '') {
      const form: Record<string, string> = {
        'like': like ? '1' : '2',
        'csrf': csrf
      };
      if (cleanBv !== '') {
        form['bvid'] = cleanBv;
      } else {
        form['aid'] = String(cleanAid);
      }
      webRes = await BiliHttp.postFormJson(
        BILI_API_BASE + '/x/web-interface/archive/like',
        form,
        undefined,
        webHeaders
      );
      if (!webRes.ok && BiliVideoApi.isTransientActionFailure(webRes)) {
        await BiliVideoApi.delayActionMs(250);
        await BiliHttp.ensureBuvid();
        webRes = await BiliHttp.postFormJson(
          BILI_API_BASE + '/x/web-interface/archive/like',
          form,
          undefined,
          webHeaders
        );
      }
      if (webRes.ok) {
        return { ok: true, code: 0, message: '', liked: like, alreadySynced: false };
      }
      if ((webRes.code === 65006 && like) || (webRes.code === 65004 && !like)) {
        DiagLog.record('LIKE', 'web_idempotent aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') + ' code=' + String(webRes.code));
        return { ok: true, code: webRes.code, message: '', liked: like, alreadySynced: true };
      }
    }

    const shouldTryApp: boolean = cleanAid > 0 && (
      csrf === '' ||
      webRes === null ||
      webRes.code === -352 ||
      webRes.code === -412 ||
      webRes.statusCode === 412 ||
      webRes.code === -111
    );
    let appRes: HttpJsonResult | null = null;
    if (shouldTryApp) {
      appRes = await BiliVideoApi.tryAppLikeVideo(cleanAid, like);
      if (appRes !== null) {
        if (appRes.ok) {
          DiagLog.record('LIKE', 'app_fallback_ok aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
            ' webCode=' + String(webRes !== null ? webRes.code : -111));
          return { ok: true, code: 0, message: '', liked: like, alreadySynced: false, usedFallback: 'app' };
        }
        if ((appRes.code === 65006 && like) || (appRes.code === 65004 && !like)) {
          DiagLog.record('LIKE', 'app_fallback_idempotent aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
            ' code=' + String(appRes.code));
          return { ok: true, code: appRes.code, message: '', liked: like, alreadySynced: true, usedFallback: 'app' };
        }
        DiagLog.record('LIKE', 'app_fallback_fail aid=' + String(cleanAid) + ' http=' + String(appRes.statusCode) +
          ' code=' + String(appRes.code));
      }
    }

    if (csrf === '' && appRes === null) {
      DiagLog.record('LIKE', 'like_fail_no_csrf aid=' + String(cleanAid));
      return { ok: false, code: -111, message: '登录校验缺失，请重新登录' };
    }
    const finalRes: HttpJsonResult | null = webRes !== null ? webRes : appRes;
    const errMsg: string = BiliVideoApi.mapActionErrorMessage(finalRes, '点赞');
    DiagLog.record('LIKE', 'like_fail aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
      ' http=' + String(finalRes !== null ? finalRes.statusCode : 0) +
      ' code=' + String(finalRes !== null ? finalRes.code : -1) + ' msg=' + errMsg);
    return {
      ok: false,
      code: finalRes !== null ? finalRes.code : -1,
      message: errMsg
    };
  }

  static async likeVideo(bvid: string, like: boolean, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoApi.likeVideoDetailed(bvid, like, aid);
    return res.ok;
  }

  /** 视频投币（补齐 buvid3/Origin/Referer 并透出精准分码提示，支持 1/2 币与是否同时点赞） */
  static async coinVideoDetailed(
    bvid: string,
    multiply: number = 1,
    aid: number = 0,
    selectLike: boolean = true
  ): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再投币' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法投币' };
    }
    const safeMultiply: number = multiply >= 2 ? 2 : 1;
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = {
      'multiply': String(safeMultiply),
      'select_like': selectLike ? '1' : '0',
      'csrf': csrf
    };
    if (cleanBv !== '') {
      form['bvid'] = cleanBv;
    } else {
      form['aid'] = String(cleanAid);
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/coin/add',
      form,
      undefined,
      BiliVideoApi.buildWebVideoHeaders(cleanBv)
    );
    if (res.ok) {
      return { ok: true, code: 0, message: '' };
    }
    const errMsg: string = BiliVideoApi.mapActionErrorMessage(res, '投币');
    DiagLog.record('COIN', 'coin_fail aid=' + String(cleanAid) + ' http=' + String(res.statusCode) +
      ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  static async coinVideo(bvid: string, multiply: number = 1, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoApi.coinVideoDetailed(bvid, multiply, aid);
    return res.ok;
  }

  /** 视频一键三连（补齐 buvid3/Origin/Referer 并透出精准分码提示） */
  static async tripleVideoDetailed(bvid: string, aid: number = 0): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再一键三连' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法三连' };
    }
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = { 'csrf': csrf };
    if (cleanBv !== '') {
      form['bvid'] = cleanBv;
    } else {
      form['aid'] = String(cleanAid);
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/archive/like/triple',
      form,
      undefined,
      BiliVideoApi.buildWebVideoHeaders(cleanBv)
    );
    if (res.ok) {
      return { ok: true, code: 0, message: '' };
    }
    const errMsg: string = BiliVideoApi.mapActionErrorMessage(res, '三连');
    DiagLog.record('TRIPLE', 'triple_fail aid=' + String(cleanAid) + ' http=' + String(res.statusCode) +
      ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  static async tripleVideo(bvid: string, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoApi.tripleVideoDetailed(bvid, aid);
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
    if (addMediaId <= 0) {
      return false;
    }
    return await BiliVideoApi.dealFavoriteFolders(
      aid,
      remove ? [] : [addMediaId],
      remove ? [addMediaId] : []
    );
  }

  /** 批量更新视频所在收藏夹（返回详细状态码与文案，对齐 B 站 Web 端表单字段并兼容 11201/11202 幂等态） */
  static async dealFavoriteFoldersDetailed(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<DealFavoriteResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanAid: number = Math.floor(aid);
    if (!Number.isFinite(cleanAid) || cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法收藏' };
    }
    const cleanAdd: number[] = [];
    for (let i = 0; i < addMediaIds.length; i++) {
      const id: number = Math.floor(addMediaIds[i]);
      if (Number.isFinite(id) && id > 0 && cleanAdd.indexOf(id) < 0) {
        cleanAdd.push(id);
      }
    }
    const cleanDel: number[] = [];
    for (let i = 0; i < delMediaIds.length; i++) {
      const id: number = Math.floor(delMediaIds[i]);
      if (Number.isFinite(id) && id > 0 && cleanDel.indexOf(id) < 0 && cleanAdd.indexOf(id) < 0) {
        cleanDel.push(id);
      }
    }
    if (cleanAdd.length === 0 && cleanDel.length === 0) {
      return { ok: true, code: 0, message: '' };
    }
    const params: Record<string, string> = {
      'rid': String(cleanAid),
      'type': '2',
      'add_media_ids': cleanAdd.join(','),
      'del_media_ids': cleanDel.join(','),
      'platform': 'web',
      'csrf': csrf
    };
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/deal',
      params
    );
    const idempotentOk: boolean =
      (res.code === 11201 && cleanDel.length === 0) ||
      (res.code === 11202 && cleanAdd.length === 0);
    if (res.ok || idempotentOk) {
      return { ok: true, code: 0, message: '' };
    }
    let errMsg: string = res.message !== '' ? res.message : '收藏更新失败，请稍后重试';
    if (res.code === -101) {
      errMsg = '登录状态已过期，请重新登录';
    } else if (res.code === -111) {
      errMsg = '登录校验失效，请重新登录';
    } else if (res.code === 11203) {
      errMsg = '收藏夹已达上限，请换一个收藏夹';
    } else if (res.code === 11010) {
      errMsg = '当前内容暂不可收藏';
    }
    DiagLog.record('FAV', 'dealFavoriteFolders fail aid=' + String(cleanAid) + ' add=' + cleanAdd.join(',') + ' del=' + cleanDel.join(',') + ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  /** 批量更新视频所在收藏夹（一次提交同时加入/移出多个收藏夹） */
  static async dealFavoriteFolders(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<boolean> {
    const res: DealFavoriteResult = await BiliVideoApi.dealFavoriteFoldersDetailed(aid, addMediaIds, delMediaIds);
    return res.ok;
  }

  /** 上报视频分享计数（/x/web-interface/share/add，返回最新分享数，未登录或失败返回 -1） */
  static async reportShare(bvid: string, aid: number): Promise<number> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || (bvid === '' && aid <= 0)) {
      return -1;
    }
    const params: Record<string, string> = { 'csrf': csrf };
    if (bvid !== '') {
      params['bvid'] = bvid;
    }
    if (aid > 0) {
      params['aid'] = String(Math.floor(aid));
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/share/add',
      params
    );
    if (res.ok && res.raw !== null) {
      const shareVal: number = asNum(res.raw['data'], -1);
      if (shareVal >= 0) {
        return Math.floor(shareVal);
      }
    }
    return -1;
  }

  static async reportHeartbeat(
    bvid: string,
    cid: number,
    playedSec: number,
    durationSec: number = 0
  ): Promise<void> {
    const incognito: boolean = PrefsStore.settings().incognitoMode;
    if (bvid !== '') {
      // 同步记入本地已看去重表（无痕模式仅驻留当次内存不落盘），防止刚看过的视频在 Story / 首页推荐中立即复现
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), bvid, !incognito);
    }
    if (incognito) {
      return;
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || bvid === '' || cid <= 0) {
      return;
    }
    const safePlayed: number = Math.max(0, Math.floor(playedSec));
    const isFinished: boolean = playedSec < 0 || (durationSec > 0 && (safePlayed + 5) >= Math.floor(durationSec));
    const progressVal: number = isFinished ? -1 : safePlayed;
    const aid: number = bvToAv(bvid);
    if (aid > 0) {
      // 优先走 B 站官方观看进度接口 /x/v2/history/report（服务端推荐系统依赖该接口过滤已看视频）
      const histRes: HttpJsonResult = await BiliHttp.postFormJson(
        BILI_API_BASE + '/x/v2/history/report',
        {
          'aid': String(aid),
          'cid': String(cid),
          'progress': String(progressVal),
          'platform': 'android',
          'csrf': csrf
        }
      );
      if (histRes.ok) {
        return;
      }
    }
    const hbForm: Record<string, string> = {
      'bvid': bvid,
      'cid': String(cid),
      'played_time': String(progressVal),
      'csrf': csrf
    };
    if (aid > 0) {
      hbForm['aid'] = String(aid);
    }
    await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/click-interface/web/heartbeat',
      hbForm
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
    if (data === null || asNum(data['code'], 0) !== 0) {
      return null;
    }
    const modelRes: Record<string, Object> | null = asObj(data['model_result']);
    if (modelRes === null) {
      return null;
    }
    const summaryText: string = asStr(modelRes['summary']).trim();
    const outline: AiOutlinePart[] = [];
    const rawOutline = modelRes['outline'];
    if (Array.isArray(rawOutline)) {
      for (let i = 0; i < rawOutline.length; i++) {
        const part: Record<string, Object> | null = asObj(rawOutline[i] as Object);
        if (part === null) {
          continue;
        }
        const pts: string[] = [];
        const ptItems: AiOutlinePoint[] = [];
        const rawPts = part['part_outline'];
        if (Array.isArray(rawPts)) {
          for (let j = 0; j < rawPts.length; j++) {
            const pObj: Record<string, Object> | null = asObj(rawPts[j] as Object);
            if (pObj !== null) {
              const txt: string = asStr(pObj['content']).trim();
              if (txt !== '') {
                pts.push(txt);
                const hasRawTs: boolean = pObj['timestamp'] !== undefined && pObj['timestamp'] !== null;
                const ptTs: number = hasRawTs ? Math.max(0, Math.floor(asNum(pObj['timestamp'], -1))) : -1;
                const ptItem: AiOutlinePoint = ptTs >= 0
                  ? { content: txt, timestamp: ptTs }
                  : { content: txt };
                ptItems.push(ptItem);
              }
            }
          }
        }
        outline.push({
          title: asStr(part['title']),
          timestamp: asNum(part['timestamp']),
          points: pts,
          pointItems: ptItems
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
      updatedAt: Date.now(),
      source: 'official'
    };
  }

  private static commentCursorMap: Map<string, CommentCursorState> = new Map<string, CommentCursorState>();
  private static commentMetaMap: Map<string, CommentFetchMeta> = new Map<string, CommentFetchMeta>();

  private static defaultCommentFetchMeta(): CommentFetchMeta {
    return {
      ok: true,
      closed: false,
      errorCode: 0,
      errorMsg: '',
      rawCount: 0,
      filteredOutCount: 0,
      hasMore: false,
      serverTotalCount: 0
    };
  }

  static getLastCommentFetchMeta(oid: string, type: number = 1): CommentFetchMeta {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0') {
      return BiliVideoApi.defaultCommentFetchMeta();
    }
    const key: string = String(type) + '_' + effectiveOid;
    const found: CommentFetchMeta | undefined = BiliVideoApi.commentMetaMap.get(key);
    return found !== undefined ? found : BiliVideoApi.defaultCommentFetchMeta();
  }

  private static putCommentMeta(key: string, meta: CommentFetchMeta): void {
    BiliVideoApi.commentMetaMap.delete(key);
    BiliVideoApi.commentMetaMap.set(key, meta);
    while (BiliVideoApi.commentMetaMap.size > 40) {
      const first: IteratorResult<string> = BiliVideoApi.commentMetaMap.keys().next();
      if (first.done) {
        break;
      }
      BiliVideoApi.commentMetaMap.delete(first.value);
    }
  }

  private static putCommentCursor(key: string, state: CommentCursorState): void {
    BiliVideoApi.commentCursorMap.delete(key);
    BiliVideoApi.commentCursorMap.set(key, state);
    while (BiliVideoApi.commentCursorMap.size > 40) {
      const first: IteratorResult<string> = BiliVideoApi.commentCursorMap.keys().next();
      if (first.done) {
        break;
      }
      BiliVideoApi.commentCursorMap.delete(first.value);
    }
  }

  private static isCommentClosedCode(code: number): boolean {
    return code === 12002 || code === 12061;
  }

  private static formatCommentError(res: HttpJsonResult): string {
    if (res.statusCode === 412 || res.code === -412) {
      return '触发风控拦截(412)';
    }
    if (res.code === -352) {
      return '风控校验失败(-352)';
    }
    if (res.code === -403) {
      return '权限校验失败(-403)';
    }
    if (res.statusCode === 0) {
      return '网络连接异常';
    }
    if (res.message !== '') {
      return res.message;
    }
    const codeVal: number = res.code !== 0 ? res.code : res.statusCode;
    return codeVal !== 0 ? ('错误码 ' + String(codeVal)) : '接口异常';
  }

  private static parseCommentPageData(
    data: Record<string, Object>,
    effectiveOid: string,
    type: number,
    includeTop: boolean,
    fallbackUpMid: number,
    extraUpMids?: number[]
  ): ParsedCommentPage {
    const out: CommentItem[] = [];
    const seen: Set<string> = new Set<string>();
    const upperObj: Record<string, Object> | null = asObj(data['upper']);
    const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
    const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
    const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
    const pushTop = (rawTop: Record<string, Object> | null): void => {
      if (rawTop === null) {
        return;
      }
      const parsedTop: CommentItem | null = parseCommentObj(rawTop, effectiveOid, type, true, upMidSet);
      if (parsedTop !== null && !seen.has(parsedTop.rpid)) {
        seen.add(parsedTop.rpid);
        out.push(parsedTop);
      }
    };
    if (includeTop) {
      if (upperObj !== null) {
        pushTop(asObj(upperObj['top']));
      }
      const topWrap: Record<string, Object> | null = asObj(data['top']);
      if (topWrap !== null) {
        pushTop(asObj(topWrap['upper']));
        pushTop(asObj(topWrap['admin']));
      }
      const topReplies = data['top_replies'];
      if (Array.isArray(topReplies)) {
        for (let i = 0; i < topReplies.length; i++) {
          pushTop(asObj(topReplies[i] as Object));
        }
      }
    }
    const replies = data['replies'];
    if (Array.isArray(replies)) {
      for (let i = 0; i < replies.length; i++) {
        const obj: Record<string, Object> | null = asObj(replies[i] as Object);
        if (obj !== null) {
          const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
          if (parsed !== null && !seen.has(parsed.rpid)) {
            seen.add(parsed.rpid);
            out.push(parsed);
          }
        }
      }
    }
    const cursorObj: Record<string, Object> | null = asObj(data['cursor']);
    const pageObj: Record<string, Object> | null = asObj(data['page']);
    let serverTotal: number = 0;
    if (cursorObj !== null) {
      serverTotal = asNum(cursorObj['all_count']);
    }
    const rootCount: number = pageObj !== null ? asNum(pageObj['count']) : 0;
    if (serverTotal <= 0 && pageObj !== null) {
      serverTotal = Math.max(asNum(pageObj['acount']), rootCount);
    }
    const nextCursor: number = cursorObj !== null ? asNum(cursorObj['next']) : 0;
    const paginationObj: Record<string, Object> | null = (cursorObj !== null ? asObj(cursorObj['pagination_reply']) : null)
      ?? asObj(data['pagination_reply']);
    const nextOffset: string = paginationObj !== null ? asStr(paginationObj['next_offset']) : '';
    const isEnd: boolean = cursorObj !== null
      ? (cursorObj['is_end'] === true)
      : (out.length === 0);
    return {
      items: out,
      detectedUpMid: detectedUpMid,
      serverTotal: serverTotal,
      rootCount: rootCount,
      isEnd: isEnd,
      nextOffset: nextOffset,
      nextCursor: nextCursor
    };
  }

  private static isUpInteractedComment(c: CommentItem): boolean {
    return c.isUpOwner === true || c.upLiked === true || c.upReplied === true;
  }

  /**
   * 评论区按热度综合打分：
   * - 以点赞数为核心主导权重，讨论回复数按点赞规模封顶加权（防止 0 赞引战/刷评倒挂高赞）；
   * - UP 主本人/赞过/回复过的评论给予温和提权，兼顾 B 站翻牌文化；
   * - 对 0-1 赞、0 回复、无图且去除表情标点后 <=4 字的水评施加轻度降权，沉至同赞段末尾。
   */
  private static computeCommentHotScore(c: CommentItem, maxLike: number): number {
    const likes: number = Math.max(0, c.likeCount);
    const replies: number = Math.max(0, c.replyCount);
    const isUp: boolean = BiliVideoApi.isUpInteractedComment(c);
    const effectiveReplies: number = likes >= 3
      ? Math.min(replies, Math.max(20, likes * 2))
      : Math.min(replies, 2);
    const replyWeight: number = effectiveReplies * 1.5;
    let upBoost: number = 0;
    if (c.isUpOwner === true) {
      upBoost += Math.max(12, Math.min(120, maxLike * 0.12));
    }
    if (c.upReplied === true) {
      upBoost += Math.max(8, Math.min(80, maxLike * 0.08));
    }
    if (c.upLiked === true) {
      upBoost += Math.max(6, Math.min(60, maxLike * 0.06));
    }
    const hasImages: boolean = c.images !== undefined && c.images.length > 0;
    let fillerPenalty: number = 0;
    if (likes <= 1 && replies === 0 && !isUp && !hasImages) {
      const plain: string = c.content
        .replace(/\[[^\]]{1,16}\]/g, '')
        .replace(/[\s,，.。!！?？~～\-_、…]/g, '');
      if (plain.length <= 4) {
        fillerPenalty = 0.4;
      }
    }
    return likes + replyWeight + upBoost - fillerPenalty;
  }

  /** 判断 /x/v2/reply/wbi/main（带 pagination_str）首屏是否混入了冷启动低赞探索评论 */
  private static isHotPageColdStartPolluted(page: ParsedCommentPage): boolean {
    if (page.serverTotal < 20) {
      return false;
    }
    let nonTopCount: number = 0;
    let maxLike: number = 0;
    let checkedTop: number = 0;
    let hasLowLikeInTop: boolean = false;
    for (let i = 0; i < page.items.length; i++) {
      const c: CommentItem = page.items[i];
      if (c.isTop) {
        continue;
      }
      nonTopCount += 1;
      if (c.likeCount > maxLike) {
        maxLike = c.likeCount;
      }
      if (checkedTop < 5) {
        checkedTop += 1;
        if (!BiliVideoApi.isUpInteractedComment(c) && c.likeCount <= 2 && c.replyCount <= 2) {
          hasLowLikeInTop = true;
        }
      }
    }
    if (nonTopCount === 0) {
      return false;
    }
    if (hasLowLikeInTop) {
      return true;
    }
    if (page.serverTotal >= 80 && maxLike < 25) {
      return true;
    }
    if (page.serverTotal >= 300 && maxLike < 60) {
      return true;
    }
    return false;
  }

  /**
   * 按热度（mode=3）页内重排与冷启动低赞后置：
   * - 置顶评论永远保留在最顶部且顺序不变；
   * - 非置顶评论按综合热度得分降序稳定排序，彻底消除低赞水评插队高赞热评；
   * - 若后续仍有分页且当前页高赞基准 >=15，将服务端探索混入的 0-2 赞离群评论暂存至延后队列，
   *   待翻页进入低赞区或到达尾页时再自然归队，做到既不顶到前排也不丢评论。
   */
  private static rankHotCommentsPage(
    items: CommentItem[],
    prevDeferred: CommentItem[],
    isEnd: boolean,
    isFirstPage: boolean,
    serverTotal: number,
    mergedWithClassic: boolean
  ): HotRankResult {
    const pinned: CommentItem[] = [];
    const normal: CommentItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < items.length; i++) {
      const c: CommentItem = items[i];
      if (seen.has(c.rpid)) {
        continue;
      }
      seen.add(c.rpid);
      if (c.isTop) {
        pinned.push(c);
      } else {
        normal.push(c);
      }
    }

    // 先测算当前页原始点赞基准，用于判断是否应释放先前延后的低赞评论
    const rawLikes: number[] = [];
    for (let i = 0; i < normal.length; i++) {
      rawLikes.push(Math.max(0, normal[i].likeCount));
    }
    rawLikes.sort((a: number, b: number) => b - a);
    const batchRefHighLike: number = rawLikes.length > 0
      ? rawLikes[Math.min(2, rawLikes.length - 1)]
      : 0;

    let carriedDeferred: CommentItem[] = [];
    if (prevDeferred.length > 0) {
      if (isEnd || batchRefHighLike < 15) {
        for (let i = 0; i < prevDeferred.length; i++) {
          const dc: CommentItem = prevDeferred[i];
          if (!seen.has(dc.rpid)) {
            seen.add(dc.rpid);
            normal.push(dc);
          }
        }
      } else {
        carriedDeferred = prevDeferred.slice();
      }
    }

    if (normal.length <= 1) {
      return {
        items: pinned.concat(normal),
        deferred: isEnd ? [] : carriedDeferred
      };
    }

    let maxLike: number = 0;
    for (let i = 0; i < normal.length; i++) {
      if (normal[i].likeCount > maxLike) {
        maxLike = normal[i].likeCount;
      }
    }
    const scored: HotScoredComment[] = [];
    for (let i = 0; i < normal.length; i++) {
      scored.push({
        item: normal[i],
        score: BiliVideoApi.computeCommentHotScore(normal[i], maxLike),
        index: i
      });
    }
    scored.sort((a: HotScoredComment, b: HotScoredComment) => {
      if (b.score !== a.score) {
        return b.score - a.score;
      }
      if (b.item.likeCount !== a.item.likeCount) {
        return b.item.likeCount - a.item.likeCount;
      }
      if (b.item.replyCount !== a.item.replyCount) {
        return b.item.replyCount - a.item.replyCount;
      }
      return a.index - b.index;
    });

    const sortedNormal: CommentItem[] = [];
    for (let i = 0; i < scored.length; i++) {
      sortedNormal.push(scored[i].item);
    }

    const refHighLike: number = sortedNormal.length > 0
      ? Math.max(0, sortedNormal[Math.min(2, sortedNormal.length - 1)].likeCount)
      : 0;

    const isColdStartOutlier = (c: CommentItem): boolean => {
      return !BiliVideoApi.isUpInteractedComment(c) &&
        c.likeCount <= 2 &&
        c.replyCount <= 2 &&
        (c.likeCount * 15) < refHighLike;
    };

    if (!isEnd && refHighLike >= 15 && sortedNormal.length >= 6) {
      const keep: CommentItem[] = [];
      const deferNow: CommentItem[] = [];
      for (let i = 0; i < sortedNormal.length; i++) {
        const c: CommentItem = sortedNormal[i];
        if (isColdStartOutlier(c)) {
          deferNow.push(c);
        } else {
          keep.push(c);
        }
      }
      const minKeep: number = Math.min(sortedNormal.length, 6);
      while (keep.length < minKeep && deferNow.length > 0) {
        const back: CommentItem | undefined = deferNow.shift();
        if (back !== undefined) {
          keep.push(back);
        }
      }
      if (deferNow.length > 0) {
        const nextDeferred: CommentItem[] = carriedDeferred.concat(deferNow);
        const cappedDeferred: CommentItem[] = nextDeferred.length > 60 ? nextDeferred.slice(0, 60) : nextDeferred;
        return {
          items: pinned.concat(keep),
          deferred: cappedDeferred
        };
      }
      return {
        items: pinned.concat(keep),
        deferred: carriedDeferred
      };
    }

    if (isEnd && isFirstPage && mergedWithClassic && serverTotal >= 30 && refHighLike >= 15) {
      const keep: CommentItem[] = [];
      for (let i = 0; i < sortedNormal.length; i++) {
        if (!isColdStartOutlier(sortedNormal[i])) {
          keep.push(sortedNormal[i]);
        }
      }
      if (keep.length >= 3) {
        return {
          items: pinned.concat(keep),
          deferred: []
        };
      }
    }

    return {
      items: pinned.concat(sortedNormal),
      deferred: isEnd ? [] : carriedDeferred
    };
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
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0') {
      return [];
    }
    const cleanSeekRpid: string = seekRpid.trim();
    const mode: number = (sort === 2 || sort === 0) ? 2 : 3; // 3=按热度 2=按时间
    const metaKey: string = String(type) + '_' + effectiveOid;
    const cursorKey: string = metaKey + '_' + String(mode);
    const isFirstPage: boolean = page <= 1;

    let acceptedPage: ParsedCommentPage | null = null;
    let acceptedSource: string = '';
    let mergedWithClassic: boolean = false;
    let lastFailCode: number = -1;
    let lastFailMsg: string = '';
    let closedCode: number = 0;
    let closedMsg: string = '';

    const noteFail = (res: HttpJsonResult): void => {
      lastFailCode = res.code !== 0 ? res.code : (res.statusCode !== 0 ? res.statusCode : -1);
      lastFailMsg = BiliVideoApi.formatCommentError(res);
    };

    const tryWbiMain = async (offsetStr: string, includeSeek: boolean): Promise<ParsedCommentPage | null> => {
      const pagPayload: ReplyPaginationPayload = { offset: offsetStr };
      const params: Record<string, string> = {
        'oid': effectiveOid,
        'type': String(type),
        'mode': String(mode),
        'pagination_str': JSON.stringify(pagPayload),
        'plat': '1',
        'web_location': '1315875'
      };
      if (includeSeek) {
        params['seek_rpid'] = cleanSeekRpid;
      }
      let res: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/v2/reply/wbi/main',
        params
      );
      if (!res.ok && res.code === -403) {
        await BiliHttp.getWbiMixinKey(true);
        res = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/v2/reply/wbi/main',
          params
        );
      }
      if (!res.ok) {
        if (BiliVideoApi.isCommentClosedCode(res.code)) {
          closedCode = res.code;
          closedMsg = res.message;
        } else {
          noteFail(res);
        }
        return null;
      }
      const data: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      if (data === null) {
        noteFail(res);
        return null;
      }
      return BiliVideoApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
    };

    const tryWbiCursorMain = async (nextVal: number, includeSeek: boolean): Promise<ParsedCommentPage | null> => {
      const params: Record<string, string> = {
        'oid': effectiveOid,
        'type': String(type),
        'mode': String(mode),
        'next': String(nextVal),
        'ps': '20',
        'plat': '1'
      };
      if (includeSeek && cleanSeekRpid !== '') {
        params['seek_rpid'] = cleanSeekRpid;
      }
      let res: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/v2/reply/wbi/main',
        params
      );
      if (!res.ok && res.code === -403) {
        await BiliHttp.getWbiMixinKey(true);
        res = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/v2/reply/wbi/main',
          params
        );
      }
      if (!res.ok) {
        if (BiliVideoApi.isCommentClosedCode(res.code)) {
          closedCode = res.code;
          closedMsg = res.message;
        } else {
          noteFail(res);
        }
        return null;
      }
      const data: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      if (data === null) {
        noteFail(res);
        return null;
      }
      return BiliVideoApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
    };

    const tryCursorMain = async (nextVal: number): Promise<ParsedCommentPage | null> => {
      await BiliHttp.ensureBuvid();
      const cursorParams: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'mode': String(mode),
        'next': String(nextVal),
        'ps': '20'
      };
      if (isFirstPage && cleanSeekRpid !== '') {
        cursorParams['seek_rpid'] = cleanSeekRpid;
      }
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply/main',
        cursorParams
      );
      if (!res.ok) {
        if (BiliVideoApi.isCommentClosedCode(res.code)) {
          closedCode = res.code;
          closedMsg = res.message;
        } else {
          noteFail(res);
        }
        return null;
      }
      const data: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      if (data === null) {
        noteFail(res);
        return null;
      }
      return BiliVideoApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
    };

    const tryLegacyReply = async (pnNum: number): Promise<ParsedCommentPage | null> => {
      await BiliHttp.ensureBuvid();
      const legacySort: string = mode === 2 ? '0' : '1';
      let res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply',
        {
          'type': String(type),
          'oid': effectiveOid,
          'sort': legacySort,
          'pn': String(pnNum),
          'ps': '20'
        }
      );
      if (!res.ok) {
        if (BiliVideoApi.isCommentClosedCode(res.code)) {
          closedCode = res.code;
          closedMsg = res.message;
        } else {
          noteFail(res);
        }
        return null;
      }
      let data: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      if (data === null) {
        noteFail(res);
        return null;
      }
      let parsed: ParsedCommentPage = BiliVideoApi.parseCommentPageData(
        data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids
      );
      // 游客态下老接口 sort=0 可能返回空列表，自动切 sort=1 兜底一次
      if (isFirstPage && parsed.items.length === 0 && legacySort === '0' && parsed.serverTotal > 0) {
        res = await BiliHttp.getJson(
          BILI_API_BASE + '/x/v2/reply',
          {
            'type': String(type),
            'oid': effectiveOid,
            'sort': '1',
            'pn': String(pnNum),
            'ps': '20'
          }
        );
        if (res.ok && res.raw !== null) {
          data = asObj(res.raw['data']);
          if (data !== null) {
            parsed = BiliVideoApi.parseCommentPageData(
              data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids
            );
          }
        }
      }
      return parsed;
    };

    let seenRpids: Set<string> = new Set<string>();
    let staleStreak: number = 0;
    let effectivePageNum: number = isFirstPage ? 1 : Math.max(2, page);
    let nextIsEnd: boolean = false;
    let prevDeferredHot: CommentItem[] = [];

    const hasNextCursorFor = (src: string, p: ParsedCommentPage, prev: CommentCursorState | undefined, curPn: number): boolean => {
      if (src === 'wbi_main') {
        return p.nextOffset !== '' || p.nextCursor > 0;
      }
      if (src === 'wbi_cursor' || src === 'main') {
        if (p.nextCursor > 0 && (prev === undefined || (prev.source !== 'main' && prev.source !== 'wbi_cursor') || p.nextCursor !== prev.nextCursor)) {
          return true;
        }
        return p.nextOffset !== '';
      }
      if (p.items.length === 0) {
        return false;
      }
      if (p.rootCount > 0 && curPn * 20 >= p.rootCount) {
        return false;
      }
      return true;
    };

    if (isFirstPage) {
      BiliVideoApi.commentCursorMap.delete(cursorKey);
      let silentEmptyFallback: ParsedCommentPage | null = null;

      // 1. 优先走 WBI 签名新版主评论接口（支持完整分页、正确按热度/按时间排序与高抗风控）
      const pWbi: ParsedCommentPage | null = await tryWbiMain('', true);
      if (closedCode !== 0) {
        AiCommentGuard.resetScopeStats(effectiveOid, type);
        BiliVideoApi.putCommentMeta(metaKey, {
          ok: true,
          closed: true,
          errorCode: closedCode,
          errorMsg: closedMsg !== '' ? closedMsg : '评论区已关闭',
          rawCount: 0,
          filteredOutCount: 0,
          hasMore: false,
          serverTotalCount: 0
        });
        return [];
      }
      if (pWbi !== null && (pWbi.items.length > 0 || pWbi.serverTotal === 0)) {
        acceptedPage = pWbi;
        acceptedSource = 'wbi_main';
      } else if (pWbi !== null) {
        silentEmptyFallback = pWbi;
      }

      // 1b. 按热度（mode=3）首屏若检测到 B 站 session_id 探索流混入低赞水评，补拉经典热度游标（不带 pagination_str）融合去重
      if (mode === 3 && cleanSeekRpid === '' && acceptedPage !== null && BiliVideoApi.isHotPageColdStartPolluted(acceptedPage)) {
        let pClassic: ParsedCommentPage | null = await tryWbiCursorMain(0, false);
        if (pClassic === null || pClassic.items.length === 0) {
          pClassic = await tryCursorMain(0);
        }
        if (pClassic !== null && pClassic.items.length > 0) {
          const mergedItems: CommentItem[] = [];
          const mergeSeen: Set<string> = new Set<string>();
          for (let i = 0; i < acceptedPage.items.length; i++) {
            const c: CommentItem = acceptedPage.items[i];
            if (c.isTop && !mergeSeen.has(c.rpid)) {
              mergeSeen.add(c.rpid);
              mergedItems.push(c);
            }
          }
          for (let i = 0; i < pClassic.items.length; i++) {
            const c: CommentItem = pClassic.items[i];
            if (!mergeSeen.has(c.rpid)) {
              mergeSeen.add(c.rpid);
              mergedItems.push(c);
            }
          }
          for (let i = 0; i < acceptedPage.items.length; i++) {
            const c: CommentItem = acceptedPage.items[i];
            if (!mergeSeen.has(c.rpid)) {
              mergeSeen.add(c.rpid);
              mergedItems.push(c);
            }
          }
          const keepWbiPaging: boolean = !acceptedPage.isEnd && acceptedPage.nextOffset !== '';
          const adoptClassicPaging: boolean = !keepWbiPaging && !pClassic.isEnd && pClassic.nextCursor > 0;
          acceptedPage = {
            items: mergedItems,
            detectedUpMid: acceptedPage.detectedUpMid > 0 ? acceptedPage.detectedUpMid : pClassic.detectedUpMid,
            serverTotal: Math.max(acceptedPage.serverTotal, pClassic.serverTotal),
            rootCount: Math.max(acceptedPage.rootCount, pClassic.rootCount),
            isEnd: adoptClassicPaging ? pClassic.isEnd : acceptedPage.isEnd,
            nextOffset: keepWbiPaging ? acceptedPage.nextOffset : (pClassic.nextOffset !== '' ? pClassic.nextOffset : acceptedPage.nextOffset),
            nextCursor: adoptClassicPaging ? pClassic.nextCursor : (acceptedPage.nextCursor > 0 ? acceptedPage.nextCursor : pClassic.nextCursor)
          };
          if (adoptClassicPaging) {
            acceptedSource = 'wbi_cursor';
          }
          mergedWithClassic = true;
        }
      }

      // 2. 若 WBI 主接口失败或静默返回空列表（all_count > 0），降级至 /x/v2/reply/main
      if (acceptedPage === null) {
        const pMain: ParsedCommentPage | null = await tryCursorMain(0);
        if (closedCode !== 0) {
          AiCommentGuard.resetScopeStats(effectiveOid, type);
          BiliVideoApi.putCommentMeta(metaKey, {
            ok: true,
            closed: true,
            errorCode: closedCode,
            errorMsg: closedMsg !== '' ? closedMsg : '评论区已关闭',
            rawCount: 0,
            filteredOutCount: 0,
            hasMore: false,
            serverTotalCount: 0
          });
          return [];
        }
        if (pMain !== null && (pMain.items.length > 0 || pMain.serverTotal === 0)) {
          acceptedPage = pMain;
          acceptedSource = 'main';
        } else if (pMain !== null && silentEmptyFallback === null) {
          silentEmptyFallback = pMain;
        }
      }

      // 3. 最终兜底老接口 /x/v2/reply（带 buvid 与正确 sort 映射）
      if (acceptedPage === null) {
        const pLeg: ParsedCommentPage | null = await tryLegacyReply(1);
        if (closedCode !== 0) {
          AiCommentGuard.resetScopeStats(effectiveOid, type);
          BiliVideoApi.putCommentMeta(metaKey, {
            ok: true,
            closed: true,
            errorCode: closedCode,
            errorMsg: closedMsg !== '' ? closedMsg : '评论区已关闭',
            rawCount: 0,
            filteredOutCount: 0,
            hasMore: false,
            serverTotalCount: 0
          });
          return [];
        }
        if (pLeg !== null && (pLeg.items.length > 0 || pLeg.serverTotal === 0)) {
          acceptedPage = pLeg;
          acceptedSource = 'legacy';
        } else if (pLeg !== null && silentEmptyFallback === null) {
          silentEmptyFallback = pLeg;
        }
      }

      if (acceptedPage === null && silentEmptyFallback !== null) {
        acceptedPage = silentEmptyFallback;
        acceptedSource = 'wbi_main';
      }

      if (acceptedPage !== null) {
        for (let i = 0; i < acceptedPage.items.length; i++) {
          seenRpids.add(acceptedPage.items[i].rpid);
        }
        nextIsEnd = acceptedPage.isEnd || !hasNextCursorFor(acceptedSource, acceptedPage, undefined, 1);
      }
    } else {
      const prevCursor: CommentCursorState | undefined = BiliVideoApi.commentCursorMap.get(cursorKey);
      if (prevCursor !== undefined && prevCursor.isEnd) {
        const prevMeta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(effectiveOid, type);
        BiliVideoApi.putCommentMeta(metaKey, {
          ok: true,
          closed: false,
          errorCode: 0,
          errorMsg: '',
          rawCount: 0,
          filteredOutCount: 0,
          hasMore: false,
          serverTotalCount: prevMeta.serverTotalCount
        });
        return [];
      }
      seenRpids = prevCursor !== undefined ? prevCursor.seenRpids : new Set<string>();
      staleStreak = prevCursor !== undefined ? prevCursor.staleStreak : 0;
      prevDeferredHot = prevCursor !== undefined ? prevCursor.deferredHotItems : [];
      let curCursor: CommentCursorState | undefined = prevCursor;
      effectivePageNum = prevCursor !== undefined ? (prevCursor.pageNum + 1) : Math.max(2, page);

      // 注意：B 站 /x/v2/reply/wbi/main 在按热度（mode=3）下通过服务端 session_id 推进翻页，
      // 连续多页返回完全相同的 next_offset 是正常现象，绝不能按“游标字符串相同”误判结束；
      // 仅根据 is_end、无可用游标或连续无新 rpid 判停，并在遇到中间空页/全重复页时自动续拉最多 2 跳。
      const maxHops: number = 3;
      for (let hop = 0; hop < maxHops; hop++) {
        let hopPage: ParsedCommentPage | null = null;
        let hopSource: string = '';
        if (curCursor !== undefined && curCursor.source === 'wbi_main' && curCursor.nextOffset !== '') {
          const pWbi: ParsedCommentPage | null = await tryWbiMain(curCursor.nextOffset, false);
          if (pWbi !== null) {
            hopPage = pWbi;
            hopSource = 'wbi_main';
          } else if (curCursor.nextCursor > 0) {
            const pMain: ParsedCommentPage | null = await tryCursorMain(curCursor.nextCursor);
            if (pMain !== null) {
              hopPage = pMain;
              hopSource = 'main';
            }
          }
        } else if (curCursor !== undefined && curCursor.source === 'wbi_cursor' && curCursor.nextCursor > 0) {
          const pWbiCur: ParsedCommentPage | null = await tryWbiCursorMain(curCursor.nextCursor, false);
          if (pWbiCur !== null) {
            hopPage = pWbiCur;
            hopSource = 'wbi_cursor';
          } else {
            const pMain: ParsedCommentPage | null = await tryCursorMain(curCursor.nextCursor);
            if (pMain !== null) {
              hopPage = pMain;
              hopSource = 'main';
            }
          }
        } else if (curCursor !== undefined && (curCursor.source === 'main' || curCursor.source === 'wbi_main') && curCursor.nextCursor > 0) {
          const pMain: ParsedCommentPage | null = await tryCursorMain(curCursor.nextCursor);
          if (pMain !== null) {
            hopPage = pMain;
            hopSource = 'main';
          }
        } else {
          const pLeg: ParsedCommentPage | null = await tryLegacyReply(effectivePageNum);
          if (pLeg !== null) {
            hopPage = pLeg;
            hopSource = 'legacy';
          }
        }

        if (hopPage === null) {
          break;
        }

        const freshItems: CommentItem[] = [];
        for (let i = 0; i < hopPage.items.length; i++) {
          const item: CommentItem = hopPage.items[i];
          if (!seenRpids.has(item.rpid)) {
            seenRpids.add(item.rpid);
            freshItems.push(item);
          }
        }
        const newRawCount: number = freshItems.length;
        const effectiveSource: string = ((hopSource === 'main' || hopSource === 'wbi_cursor') && hopPage.nextOffset !== '' && (mode !== 3 || hopPage.nextCursor <= 0))
          ? 'wbi_main'
          : hopSource;
        const canContinue: boolean = !hopPage.isEnd && hasNextCursorFor(effectiveSource, hopPage, curCursor, effectivePageNum);
        acceptedPage = {
          items: freshItems,
          detectedUpMid: hopPage.detectedUpMid,
          serverTotal: hopPage.serverTotal,
          rootCount: hopPage.rootCount,
          isEnd: hopPage.isEnd,
          nextOffset: hopPage.nextOffset,
          nextCursor: hopPage.nextCursor
        };
        acceptedSource = effectiveSource;

        if (newRawCount > 0) {
          staleStreak = 0;
          nextIsEnd = !canContinue;
          break;
        }

        staleStreak += 1;
        if (!canContinue || staleStreak >= 2) {
          nextIsEnd = true;
          break;
        }

        // 中间空页或偶发全重叠页：更新游标继续下一跳
        curCursor = {
          source: effectiveSource,
          nextOffset: hopPage.nextOffset,
          nextCursor: hopPage.nextCursor,
          isEnd: false,
          seenRpids: seenRpids,
          staleStreak: staleStreak,
          pageNum: effectivePageNum,
          deferredHotItems: prevDeferredHot
        };
        effectivePageNum += 1;
        nextIsEnd = false;
      }
    }

    if (acceptedPage === null) {
      if (isFirstPage) {
        AiCommentGuard.resetScopeStats(effectiveOid, type);
      }
      const prevMeta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(effectiveOid, type);
      BiliVideoApi.putCommentMeta(metaKey, {
        ok: false,
        closed: false,
        errorCode: lastFailCode,
        errorMsg: lastFailMsg !== '' ? lastFailMsg : '评论加载失败',
        rawCount: 0,
        filteredOutCount: 0,
        hasMore: !isFirstPage && prevMeta.hasMore,
        serverTotalCount: isFirstPage ? 0 : prevMeta.serverTotalCount
      });
      return [];
    }

    let preparedItems: CommentItem[] = acceptedPage.items;
    let nextDeferredHot: CommentItem[] = [];
    if (mode === 3 && cleanSeekRpid === '') {
      const ranked: HotRankResult = BiliVideoApi.rankHotCommentsPage(
        acceptedPage.items,
        prevDeferredHot,
        nextIsEnd,
        isFirstPage,
        acceptedPage.serverTotal,
        mergedWithClassic
      );
      preparedItems = ranked.items;
      nextDeferredHot = ranked.deferred;
    }

    BiliVideoApi.putCommentCursor(cursorKey, {
      source: acceptedSource,
      nextOffset: acceptedPage.nextOffset,
      nextCursor: acceptedPage.nextCursor,
      isEnd: nextIsEnd,
      seenRpids: seenRpids,
      staleStreak: staleStreak,
      pageNum: effectivePageNum,
      deferredHotItems: nextDeferredHot
    });

    const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(
      preparedItems, acceptedPage.detectedUpMid, false
    );
    AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, isFirstPage);
    const prevMeta2: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(effectiveOid, type);
    BiliVideoApi.putCommentMeta(metaKey, {
      ok: true,
      closed: false,
      errorCode: 0,
      errorMsg: '',
      rawCount: preparedItems.length,
      filteredOutCount: Math.max(0, preparedItems.length - outcome.items.length),
      hasMore: !nextIsEnd,
      serverTotalCount: acceptedPage.serverTotal > 0 ? acceptedPage.serverTotal : (isFirstPage ? 0 : prevMeta2.serverTotalCount)
    });
    return outcome.items;
  }

  /** 按评论区 oid/type 与根评论/目标评论 rpid 精确定位评论楼层（供消息通知直达与回复） */
  static async fetchCommentThread(
    oid: string,
    type: number,
    rootRpid: string,
    targetRpid: string = '',
    fallbackUpMid: number = 0,
    extraUpMids?: number[]
  ): Promise<CommentThreadResult> {
    const effectiveOid: string = normalizeReplyOid(oid);
    const cleanRoot: string = rootRpid.trim();
    const cleanTarget: string = targetRpid.trim();
    const seedRoot: string = cleanRoot !== '' ? cleanRoot : cleanTarget;
    if (effectiveOid === '' || effectiveOid === '0' || seedRoot === '' || type <= 0) {
      return { ok: false, root: null, replies: [], totalCount: 0, hasMore: false, errorMsg: '评论定位参数无效' };
    }
    await BiliHttp.ensureBuvid();

    const hasRpid = (arr: CommentItem[], id: string): boolean => {
      if (id === '') {
        return false;
      }
      for (let i = 0; i < arr.length; i++) {
        if (arr[i].rpid === id) {
          return true;
        }
      }
      return false;
    };

    const parseReplyArray = (rawArr: Object | undefined, upMidSet: Set<string>): CommentItem[] => {
      const out: CommentItem[] = [];
      if (!Array.isArray(rawArr)) {
        return out;
      }
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < rawArr.length; i++) {
        const obj: Record<string, Object> | null = asObj(rawArr[i] as Object);
        if (obj === null) {
          continue;
        }
        const item: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
        if (item !== null && !seen.has(item.rpid)) {
          seen.add(item.rpid);
          out.push(item);
        }
      }
      return out;
    };

    const tryDetailApi = async (rId: string, anchorId: string): Promise<CommentThreadResult | null> => {
      const params: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'root': rId,
        'ps': '20'
      };
      if (anchorId !== '' && anchorId !== rId) {
        params['rpid'] = anchorId;
      }
      const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/v2/reply/detail', params);
      if (!res.ok || res.raw === null) {
        return null;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      if (data === null) {
        return null;
      }
      const upperObj: Record<string, Object> | null = asObj(data['upper']);
      const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
      const rootObj: Record<string, Object> | null = asObj(data['root']);
      const rootItem: CommentItem | null = rootObj !== null ? parseCommentObj(rootObj, effectiveOid, type, false, upMidSet) : null;
      if (rootItem === null) {
        return null;
      }
      const subItems: CommentItem[] = parseReplyArray(rootObj !== null ? rootObj['replies'] : undefined, upMidSet);
      const totalCnt: number = Math.max(rootItem.replyCount, subItems.length);
      return {
        ok: true,
        root: rootItem,
        replies: subItems,
        totalCount: totalCnt,
        hasMore: totalCnt > subItems.length,
        errorMsg: ''
      };
    };

    // 1. 若明确是楼中楼子回复，优先走 /x/v2/reply/detail + rpid 直接锚定目标子评论附近 20 条
    if (cleanRoot !== '' && cleanTarget !== '' && cleanTarget !== cleanRoot) {
      const detailRes: CommentThreadResult | null = await tryDetailApi(cleanRoot, cleanTarget);
      if (detailRes !== null && (hasRpid(detailRes.replies, cleanTarget) || detailRes.replies.length > 0 || detailRes.totalCount === 0)) {
        return detailRes;
      }
    }

    // 2. 走 /x/v2/reply/reply 拉取根评论及子回复（一级评论无回复时也能完整返回 data.root）
    let lastErrMsg: string = '';
    const replyRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply/reply',
      {
        'type': String(type),
        'oid': effectiveOid,
        'root': seedRoot,
        'pn': '1',
        'ps': '20'
      }
    );
    if (replyRes.ok && replyRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(replyRes.raw['data']);
      if (data !== null) {
        const upperObj: Record<string, Object> | null = asObj(data['upper']);
        const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
        const rootObj: Record<string, Object> | null = asObj(data['root']);
        const rootItem: CommentItem | null = rootObj !== null ? parseCommentObj(rootObj, effectiveOid, type, false, upMidSet) : null;
        if (rootItem !== null) {
          let subItems: CommentItem[] = parseReplyArray(data['replies'], upMidSet);
          const pageObj: Record<string, Object> | null = asObj(data['page']);
          const pageCnt: number = pageObj !== null ? asNum(pageObj['count'], 0) : 0;
          const totalCnt: number = Math.max(pageCnt, rootItem.replyCount, subItems.length);
          // 若目标子回复在末页（新收到的回复常位于时间序末尾），自动补拉末页
          if (cleanTarget !== '' && cleanTarget !== rootItem.rpid && !hasRpid(subItems, cleanTarget) && pageCnt > 20) {
            const lastPn: number = Math.ceil(pageCnt / 20);
            if (lastPn > 1) {
              const tailRes: HttpJsonResult = await BiliHttp.getJson(
                BILI_API_BASE + '/x/v2/reply/reply',
                {
                  'type': String(type),
                  'oid': effectiveOid,
                  'root': seedRoot,
                  'pn': String(lastPn),
                  'ps': '20'
                }
              );
              if (tailRes.ok && tailRes.raw !== null) {
                const tailData: Record<string, Object> | null = asObj(tailRes.raw['data']);
                if (tailData !== null) {
                  const tailSubs: CommentItem[] = parseReplyArray(tailData['replies'], upMidSet);
                  if (hasRpid(tailSubs, cleanTarget)) {
                    subItems = tailSubs;
                  }
                }
              }
            }
          }
          return {
            ok: true,
            root: rootItem,
            replies: subItems,
            totalCount: totalCnt,
            hasMore: totalCnt > subItems.length,
            errorMsg: ''
          };
        }
      }
    } else {
      if (replyRes.code === 12022) {
        lastErrMsg = '该评论可能已被删除';
      } else if (BiliVideoApi.isCommentClosedCode(replyRes.code)) {
        lastErrMsg = replyRes.message !== '' ? replyRes.message : '评论区已关闭';
      } else if (replyRes.message !== '') {
        lastErrMsg = replyRes.message;
      }
    }

    // 3. 兜底：若通知仅含子评论 rpid 而缺失 root_id，借助 /x/v2/reply/main?seek_rpid 反查真实根评论
    const seekId: string = cleanTarget !== '' ? cleanTarget : seedRoot;
    const seekRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply/main',
      {
        'type': String(type),
        'oid': effectiveOid,
        'mode': '3',
        'seek_rpid': seekId,
        'ps': '5'
      }
    );
    if (seekRes.ok && seekRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(seekRes.raw['data']);
      const replies = data !== null ? data['replies'] : undefined;
      if (data !== null && Array.isArray(replies) && replies.length > 0) {
        const firstObj: Record<string, Object> | null = asObj(replies[0] as Object);
        const upperObj: Record<string, Object> | null = asObj(data['upper']);
        const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
        const rootItem: CommentItem | null = firstObj !== null ? parseCommentObj(firstObj, effectiveOid, type, false, upMidSet) : null;
        if (rootItem !== null) {
          const previewSubs: CommentItem[] = parseReplyArray(firstObj !== null ? firstObj['replies'] : undefined, upMidSet);
          if (rootItem.rpid === seedRoot || rootItem.rpid === cleanTarget || hasRpid(previewSubs, seekId)) {
            if (rootItem.rpid !== seedRoot && rootItem.replyCount > previewSubs.length) {
              const resolvedDetail: CommentThreadResult | null = await tryDetailApi(rootItem.rpid, seekId);
              if (resolvedDetail !== null) {
                return resolvedDetail;
              }
            }
            return {
              ok: true,
              root: rootItem,
              replies: previewSubs,
              totalCount: Math.max(rootItem.replyCount, previewSubs.length),
              hasMore: rootItem.replyCount > previewSubs.length,
              errorMsg: ''
            };
          }
        }
      }
    }

    return {
      ok: false,
      root: null,
      replies: [],
      totalCount: 0,
      hasMore: false,
      errorMsg: lastErrMsg !== '' ? lastErrMsg : '未找到对应评论，可能已被删除'
    };
  }

  static async fetchSubComments(
    oid: string,
    type: number,
    rootRpid: string,
    page: number = 1,
    fallbackUpMid: number = 0,
    extraUpMids?: number[]
  ): Promise<CommentItem[]> {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0') {
      return [];
    }
    await BiliHttp.ensureBuvid();
    const subSort: number = PrefsStore.settings().subReplySortMode;
    const reqParams: Record<string, string> = {
      'type': String(type),
      'oid': effectiveOid,
      'root': rootRpid,
      'pn': String(page),
      'ps': '20'
    };
    if (subSort === 2 || subSort === 3) {
      reqParams['sort'] = String(subSort);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply/reply',
      reqParams
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const upperObj: Record<string, Object> | null = data !== null ? asObj(data['upper']) : null;
    const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
    const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
    const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
    const replies = data !== null ? data['replies'] : undefined;
    if (!Array.isArray(replies)) {
      return [];
    }
    const out: CommentItem[] = [];
    for (let i = 0; i < replies.length; i++) {
      const obj: Record<string, Object> | null = asObj(replies[i] as Object);
      if (obj !== null) {
        const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
        if (parsed !== null) {
          out.push(parsed);
        }
      }
    }
    if (subSort === 3 && out.length > 1) {
      out.sort((a: CommentItem, b: CommentItem) => b.likeCount - a.likeCount);
    } else if (subSort === 2 && out.length > 1) {
      out.sort((a: CommentItem, b: CommentItem) => b.ctime - a.ctime);
    }
    const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(out, detectedUpMid, true);
    AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
    return outcome.items;
  }

  /** 拉取楼中楼完整对话链（/x/v2/reply/dialog/cursor，按时间正序分页） */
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
    const emptyPage: CommentDialogPage = {
      items: [],
      nextMinFloor: 0,
      nextOffset: '',
      hasMore: false,
      totalMaxFloor: 0
    };
    const effectiveOid: string = normalizeReplyOid(oid);
    const cleanRoot: string = rootRpid.trim();
    const cleanDialog: string = dialogRpid.trim();
    if (effectiveOid === '' || effectiveOid === '0' || cleanRoot === '' || cleanDialog === '') {
      return emptyPage;
    }
    await BiliHttp.ensureBuvid();
    const safeSize: number = Math.max(5, Math.min(20, Math.floor(size)));
    const reqParams: Record<string, string> = {
      'type': String(type),
      'oid': effectiveOid,
      'root': cleanRoot,
      'dialog': cleanDialog,
      'size': String(safeSize)
    };
    if (minFloor > 0) {
      reqParams['min_floor'] = String(Math.floor(minFloor));
    }
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/reply/dialog/cursor',
      reqParams
    );
    let data: Record<string, Object> | null = (res.ok && res.raw !== null) ? asObj(res.raw['data']) : null;
    let rawReplies = data !== null ? data['replies'] : undefined;
    // 部分版本翻页需使用 pagination_str 兜底
    if (minFloor > 0 && paginationOffset.trim() !== '' && (!Array.isArray(rawReplies) || rawReplies.length === 0)) {
      const pagPayload: ReplyPaginationPayload = { offset: paginationOffset.trim() };
      const fallbackParams: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'root': cleanRoot,
        'dialog': cleanDialog,
        'size': String(safeSize),
        'pagination_str': JSON.stringify(pagPayload)
      };
      const res2: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply/dialog/cursor',
        fallbackParams
      );
      if (res2.ok && res2.raw !== null) {
        const d2: Record<string, Object> | null = asObj(res2.raw['data']);
        if (d2 !== null && Array.isArray(d2['replies']) && (d2['replies'] as Object[]).length > 0) {
          res = res2;
          data = d2;
          rawReplies = d2['replies'];
        }
      }
    }
    if (!res.ok || data === null || !Array.isArray(rawReplies)) {
      return emptyPage;
    }
    const upperObj: Record<string, Object> | null = asObj(data['upper']);
    const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
    const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
    const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
    const out: CommentItem[] = [];
    for (let i = 0; i < rawReplies.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawReplies[i] as Object);
      if (obj !== null) {
        const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
        if (parsed !== null) {
          out.push(parsed);
        }
      }
    }
    const cursorObj: Record<string, Object> | null = asObj(data['cursor']);
    const dialogMeta: Record<string, Object> | null = asObj(data['dialog']);
    const isEnd: boolean = cursorObj !== null && cursorObj['is_end'] === true;
    const curMaxFloor: number = cursorObj !== null ? asNum(cursorObj['max_floor'], 0) : 0;
    const curNext: number = cursorObj !== null ? asNum(cursorObj['next'], 0) : 0;
    const nextMinFloor: number = curNext > 0 ? curNext : (curMaxFloor > 0 ? curMaxFloor + 1 : 0);
    const pagReply: Record<string, Object> | null = cursorObj !== null ? asObj(cursorObj['pagination_reply']) : null;
    const nextOffset: string = pagReply !== null ? asStr(pagReply['next_offset']) : '';
    const totalMaxFloor: number = dialogMeta !== null ? asNum(dialogMeta['max_floor'], 0) : 0;
    const reachedDialogMax: boolean = totalMaxFloor > 0 && curMaxFloor >= totalMaxFloor;
    const hasMore: boolean = !isEnd &&
      !reachedDialogMax &&
      out.length >= safeSize &&
      (nextMinFloor > minFloor || nextOffset !== '');
    const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(out, detectedUpMid, true);
    AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
    return {
      items: outcome.items,
      nextMinFloor: nextMinFloor,
      nextOffset: nextOffset,
      hasMore: hasMore,
      totalMaxFloor: totalMaxFloor
    };
  }

  static async likeComment(oid: string, type: number, rpid: string, like: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/reply/action',
      {
        'type': String(type),
        'oid': effectiveOid,
        'rpid': rpid,
        'action': like ? '1' : '0',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  static lastCommentError: string = '';
  static lastPostedComment: CommentItem | null = null;

  static currentUserMid(): number {
    const cMid: number = BiliHttp.cookieMid();
    if (cMid > 0) {
      return cMid;
    }
    const prof: AccountProfile | null = PrefsStore.loadCachedProfile();
    return prof !== null && prof.mid > 0 ? Math.floor(prof.mid) : 0;
  }

  static canDeleteComment(c: CommentItem, ownerMid: number = 0): boolean {
    if (!BiliHttp.hasLoginCookie() || c.rpid.trim() === '') {
      return false;
    }
    const myMid: number = BiliVideoApi.currentUserMid();
    if (myMid <= 0) {
      return false;
    }
    return (c.mid > 0 && c.mid === myMid) || (ownerMid > 0 && ownerMid === myMid);
  }

  static async deleteComment(oid: string, type: number, rpid: string): Promise<boolean> {
    BiliVideoApi.lastCommentError = '';
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    const cleanRpid: string = rpid.trim();
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0' || cleanRpid === '') {
      BiliVideoApi.lastCommentError = csrf === '' ? '请先登录 B 站账号' : '评论参数无效';
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/reply/del',
      {
        'type': String(type),
        'oid': effectiveOid,
        'rpid': cleanRpid,
        'csrf': csrf
      }
    );
    if (!res.ok) {
      if (res.code === 12006 || res.code === 12022 || res.code === -404) {
        BiliVideoApi.lastCommentError = res.message !== '' ? res.message : '评论不存在或已被删除';
      } else {
        BiliVideoApi.lastCommentError = res.message !== '' ? res.message : '删除评论失败';
      }
    }
    return res.ok;
  }

  static async postComment(
    oid: string,
    type: number,
    message: string,
    root: string = '',
    parent: string = '',
    pictures?: UploadedDynPic[]
  ): Promise<boolean> {
    BiliVideoApi.lastCommentError = '';
    BiliVideoApi.lastPostedComment = null;
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    const clean: string = message.trim();
    const hasPics: boolean = pictures !== undefined && pictures.length > 0;
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0' || (clean === '' && !hasPics)) {
      BiliVideoApi.lastCommentError = csrf === ''
        ? '请先登录 B 站账号'
        : ((effectiveOid === '' || effectiveOid === '0') ? '视频标识无效，请稍后重试' : '请输入评论内容或选择图片');
      return false;
    }
    const form: Record<string, string> = {
      'type': String(type),
      'oid': effectiveOid,
      'message': clean !== '' ? clean : '[图片]',
      'plat': '1',
      'csrf': csrf
    };
    if (root !== '') {
      form['root'] = root;
      form['parent'] = parent !== '' ? parent : root;
    }
    if (hasPics && pictures !== undefined) {
      const picArr: ReplyPicturePayload[] = [];
      for (let i = 0; i < pictures.length; i++) {
        const p: UploadedDynPic = pictures[i];
        if (p.imgSrc !== '') {
          picArr.push({
            img_src: p.imgSrc,
            img_width: p.imgWidth > 0 ? p.imgWidth : 1080,
            img_height: p.imgHeight > 0 ? p.imgHeight : 1080,
            img_size: p.imgSize > 0 ? Number(p.imgSize.toFixed(2)) : 100
          });
        }
      }
      if (picArr.length > 0) {
        form['pictures'] = JSON.stringify(picArr);
      }
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(BILI_API_BASE + '/x/v2/reply/add', form);
    if (!res.ok) {
      BiliVideoApi.lastCommentError = res.message !== '' ? res.message : '发表评论失败';
    } else if (res.raw !== null) {
      const dataObj: Record<string, Object> | null = asObj(res.raw['data']);
      const replyObj: Record<string, Object> | null = dataObj !== null ? asObj(dataObj['reply']) : null;
      if (replyObj !== null) {
        BiliVideoApi.lastPostedComment = parseCommentObj(replyObj, effectiveOid, type, false, new Set<string>());
      }
    }
    return res.ok;
  }

  /** 评论点踩 / 取消点踩 */
  static async dislikeComment(oid: string, type: number, rpid: string, dislike: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/reply/hate',
      {
        'type': String(type),
        'oid': effectiveOid,
        'rpid': rpid,
        'action': dislike ? '1' : '0',
        'csrf': csrf
      }
    );
    return res.ok;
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
    return d !== null ? asStr(d['total']) : '';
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
        if (so === null) {
          continue;
        }
        let u: string = asStr(so['subtitle_url']);
        if (u.startsWith('//')) {
          u = 'https:' + u;
        }
        if (u !== '') {
          subs.push({
            id: asStr(so['id_str'] ?? so['id']),
            lan: asStr(so['lan']),
            lanDoc: asStr(so['lan_doc']) !== '' ? asStr(so['lan_doc']) : asStr(so['lan']),
            url: u
          });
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
    const lastPlayTimeMs: number = asNum(d['last_play_time']);
    const lastPlayCid: number = asNum(d['last_play_cid']);
    const opts: Record<string, Object> | null = asObj(d['options']);
    const is360Opt: boolean = opts !== null && (opts['is_360'] === true || asNum(opts['is_360']) === 1);
    const subLans: string[] = [];
    for (let i = 0; i < subs.length; i++) {
      subLans.push(subs[i].lan + '(' + subs[i].lanDoc + ')');
    }
    DiagLog.record('PLAYER', 'v2 meta bvid=' + bvid + ' cid=' + String(cid) + ' subs=' + String(subs.length) +
      (subLans.length > 0 ? ('[' + subLans.join(',') + ']') : '') + ' vps=' + String(vps.length));
    return {
      subtitles: subs,
      viewPoints: vps,
      lastPlayTimeMs: lastPlayTimeMs > 0 ? lastPlayTimeMs : 0,
      lastPlayCid: lastPlayCid > 0 ? lastPlayCid : 0,
      is360: is360Opt
    };
  }

  /** 计算单条字幕轨的中文语言匹配优先级（0 表示非中文轨，分值越高越优先：人工简体 > 人工繁体 > AI 简体 > AI 繁体） */
  static chineseSubtitlePriority(track: SubtitleTrackMeta): number {
    const lan: string = track.lan.trim().toLowerCase();
    const doc: string = track.lanDoc.trim().toLowerCase();
    const isAi: boolean = lan.startsWith('ai-') || doc.indexOf('自动') >= 0 || doc.indexOf('ai') >= 0;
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

  /** 拉取指定 CC / AI 字幕轨道的时间轴文本 */
  static async fetchSubtitleCuesByUrl(url: string): Promise<SubtitleCue[]> {
    if (url === '') {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(url, {});
    if (res.raw === null) {
      return [];
    }
    const body = res.raw['body'];
    if (!Array.isArray(body)) {
      return [];
    }
    const cues: SubtitleCue[] = [];
    for (let i = 0; i < body.length; i++) {
      const co: Record<string, Object> | null = asObj(body[i] as Object);
      if (co === null) {
        continue;
      }
      const text: string = asStr(co['content']).trim();
      if (text !== '') {
        cues.push({
          fromSec: asNum(co['from']),
          toSec: asNum(co['to']),
          content: text
        });
      }
    }
    return cues;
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
        const titlePart: string = asStr(eo['title']);
        const longTitle: string = asStr(eo['long_title']);
        const label: string = longTitle !== '' ? ('第' + titlePart + '话 ' + longTitle) : ('第' + titlePart + '话');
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
            const showTitle: string = asStr(seo['show_title']).trim();
            const sTitlePart: string = asStr(seo['title']).trim();
            const sLongTitle: string = asStr(seo['long_title']).trim();
            const sLabel: string = showTitle !== ''
              ? showTitle
              : (sTitlePart !== '' && sLongTitle !== ''
                ? (sTitlePart + ' ' + sLongTitle)
                : (sTitlePart !== '' ? sTitlePart : (sLongTitle !== '' ? sLongTitle : (secTitle !== '' ? secTitle : '预告'))));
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
    const seasonTypeNum: number = asNum(r['type'] ?? r['season_type'] ?? r['show_season_type'], 0);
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
      title: curEp !== null ? (sTitle + ' ' + curEp.title) : sTitle,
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

  /** 拉取番剧 / 影视 PGC 播放流（DASH + 直链兜底） */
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
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/pgc/player/web/playurl', params);
    if (!res.ok || res.raw === null) {
      return null;
    }
    const d: Record<string, Object> | null = asObj(res.raw['result']);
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
    return {
      quality: asNum(d['quality'], qn),
      acceptQuality: acceptQ,
      acceptDescription: acceptDesc,
      durationMs: asNum(d['timelength'], 0),
      dashVideos: dashVideos,
      dashAudios: dashAudios,
      durlFallbackUrl: durlUrl
    };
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
