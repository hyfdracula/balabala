import { DiagLog } from '../../common/DiagLog';
import {
  CommentJumpExtractResult,
  extractCommentJumpMeta,
  mergeWordSearchLinksByRpid,
  shouldEnrichWordSearchViaGrpc
} from '../../common/CommentLinkHelper';
import {
  buildMentionAtNameToMidPayload,
  CommentMentionUser,
  enrichCommentListReplyMentions,
  enrichReplyPrefixMentionLink,
  extractReplyPrefixMentionName,
  extractUnresolvedAtNamesFromDraft,
  mergeMentionLinksIntoJumpLinks,
  normalizeMentionUname,
  parseMentionSearchResponse
} from '../../common/CommentMentionHelper';
import { Format } from '../../common/Format';
import { rememberAdaptiveImageRatio } from '../../common/AdaptiveImageRules';
import { extractOfficialVerifyFromUserRaw, normalizeOfficialVerifyType } from '../../common/OfficialVerifyRules';
import { AccountProfile, CommentItem, UploadedDynPic } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { bvToAv } from '../net/Md5';
import {
  BILI_GRPC_BASE,
  BILI_GRPC_REPLY_DETAIL_LIST,
  BILI_GRPC_REPLY_DIALOG_LIST,
  BILI_GRPC_REPLY_MAIN_LIST,
  buildReplyGrpcHeaders,
  decodeDetailListReply,
  decodeDialogListReply,
  decodeGrpcStatusFromHeaders,
  decodeMainListReply,
  encodeDetailListReq,
  encodeDialogListReq,
  encodeMainListReq,
  frameGrpcPayload,
  GrpcDetailListDecoded,
  GrpcDialogListDecoded,
  GrpcMainListDecoded,
  GrpcReplyRaw,
  GrpcStatusDecoded,
  GrpcUnframeResult,
  replyCursorChannelTag,
  shouldUseGuestReplyGrpc,
  unframeGrpcPayload
} from './BiliReplyGrpcCodec';
import { AiCommentGuard } from '../filter/AiCommentGuard';
import { extractChargedCommentDesc } from '../comment/ChargedCommentRules';
import {
  CommentFetchMeta,
  computeReverseSubReplyPagePlan,
  isHotPageSubPreviewDepleted,
  mergeCommentListsPreferringSubReplies,
  mergeUniqueComments,
  resolveEffectiveSubReplySort,
  resolveWbiCursorInitialSource,
  shouldPreferWbiCursorForMainComments,
  sortSubRepliesLocal,
  SUB_REPLY_SORT_HOT,
  SUB_REPLY_SORT_TIME_ASC,
  SUB_REPLY_SORT_TIME_DESC,
  SubReplyReversePagePlan
} from '../comment/CommentThreadHelpers';
import { CommentFilterOutcome, HomeFilterEngine, isSoftAdText } from '../filter/HomeFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';
import { BiliEmoteApi } from './BiliEmoteApi';
import { asNum, asObj, asStr } from './BiliApiJson';

export { CommentFetchMeta } from '../comment/CommentThreadHelpers';

export interface CommentThreadResult {
  ok: boolean;
  root: CommentItem | null;
  replies: CommentItem[];
  totalCount: number;
  hasMore: boolean;
  hasPrev?: boolean;
  errorMsg: string;
}

export interface CommentDialogPage {
  items: CommentItem[];
  nextMinFloor: number;
  nextOffset: string;
  hasMore: boolean;
  totalMaxFloor: number;
  ok?: boolean;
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
  source: string; // 'grpc_main' | 'wbi_main' | 'wbi_cursor' | 'main' | 'legacy'
  nextOffset: string;
  nextCursor: number;
  isEnd: boolean;
  seenRpids: Set<string>;
  staleStreak: number;
  pageNum: number;
  deferredHotItems: CommentItem[];
  wsGrpcOffset?: string;
  wsGrpcCursor?: number;
}

interface SubReplyCursorState {
  sortMode: number;
  detailMode: boolean;
  detailApiMode: number;
  detailNext: number;
  detailPrev: number;
  reverseNextPn: number;
  grpcMode: boolean;
  grpcOffset: string;
  grpcPrevOffset: string;
  hasMore: boolean;
  hasPrev: boolean;
  ok: boolean;
}

interface GrpcTransportResult {
  ok: boolean;
  payload: Uint8Array | null;
  bizCode: number;
  errorMsg: string;
  closed: boolean;
}

interface ParsedSubReplyPage {
  items: CommentItem[];
  detectedUpMid: number;
  totalCount: number;
}

interface ParsedDetailPage {
  items: CommentItem[];
  detectedUpMid: number;
  nextVal: number;
  prevVal: number;
  isBegin: boolean;
  isEnd: boolean;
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

  const unameVal: string = member !== null ? asStr(member['uname']) : '用户';
  if (commentMid > 0 && unameVal !== '' && unameVal !== '用户') {
    BiliCommentApi.rememberMentionMid(unameVal, commentMid);
  }

  const jumpMeta: CommentJumpExtractResult = extractCommentJumpMeta(contentObj);
  const isGoods: boolean = jumpMeta.isGoods;
  const contentText: string = contentObj !== null ? asStr(contentObj['message']) : '';
  const prefixTargetName: string = extractReplyPrefixMentionName(contentText);
  const prefixCachedMid: number = prefixTargetName !== ''
    ? BiliCommentApi.lookupCachedMentionMid(prefixTargetName)
    : 0;
  const enrichedJumpLinks = enrichReplyPrefixMentionLink(
    jumpMeta.jumpLinks.length > 0 ? jumpMeta.jumpLinks : undefined,
    contentText,
    commentMid,
    unameVal,
    prefixCachedMid
  );

  const blockGoods: boolean = PrefsStore.settings().blockGoodsComment;
  const blockSoftAd: boolean = PrefsStore.settings().blockSoftAdComment;
  const subs: CommentItem[] = [];
  const rawSubs = raw['replies'];
  if (Array.isArray(rawSubs)) {
    for (let i = 0; i < rawSubs.length && subs.length < 3; i++) {
      const subObj: Record<string, Object> | null = asObj(rawSubs[i] as Object);
      if (subObj !== null) {
        const subParsed: CommentItem | null = parseCommentObj(subObj, oid, type, false, upMidSet);
        if (subParsed !== null &&
          (!blockGoods || subParsed.isGoods !== true) &&
          (!blockSoftAd || !isSoftAdText(subParsed.content))) {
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
            const normalized: string = Format.imgUrl(src, 720);
            rememberAdaptiveImageRatio(normalized, asNum(picObj['img_width'], 0), asNum(picObj['img_height'], 0));
            imgs.push(normalized);
          }
        }
      }
    }
  }

  let cardUpLiked: boolean = false;
  const cardLabelTexts: string[] = [];
  const cardLabels = raw['card_label'];
  if (Array.isArray(cardLabels)) {
    for (let i = 0; i < cardLabels.length; i++) {
      const lblObj: Record<string, Object> | null = asObj(cardLabels[i] as Object);
      if (lblObj !== null) {
        const lblText: string = asStr(lblObj['text_content']);
        if (lblText !== '') {
          cardLabelTexts.push(lblText);
          if (lblText.indexOf('UP主觉得很赞') >= 0) {
            cardUpLiked = true;
          }
        }
      }
    }
  }
  const rawChargedDesc: string = replyCtrl !== null ? asStr(replyCtrl['charged_desc']) : '';
  const chargedDesc: string = extractChargedCommentDesc(raw['attr'], rawChargedDesc, cardLabelTexts);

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
  const officialVerify: number = extractOfficialVerifyFromUserRaw(member).type;

  const rawRootRpid: string = asStr(raw['root_str'] ?? raw['root']).trim();
  const rawParentRpid: string = asStr(raw['parent_str'] ?? raw['parent']).trim();
  const rawDialogRpid: string = asStr(raw['dialog_str'] ?? raw['dialog']).trim();
  const rootRpid: string = (rawRootRpid !== '' && rawRootRpid !== '0') ? rawRootRpid : '';
  const parentRpid: string = (rawParentRpid !== '' && rawParentRpid !== '0') ? rawParentRpid : '';
  const dialogRpid: string = (rawDialogRpid !== '' && rawDialogRpid !== '0') ? rawDialogRpid : '';

  const item: CommentItem = {
    rpid: rpid,
    oid: oid,
    type: type,
    mid: commentMid,
    uname: unameVal,
    avatar: member !== null ? Format.avatarUrl(asStr(member['avatar']), 96) : '',
    level: levelInfo !== null ? asNum(levelInfo['current_level']) : 0,
    content: contentText,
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
    jumpLinks: enrichedJumpLinks,
    upLiked: upLiked,
    upReplied: upReplied,
    isCharged: chargedDesc !== '' ? true : undefined,
    chargedDesc: chargedDesc !== '' ? chargedDesc : undefined,
    sign: sign,
    vipStatus: vipStatus,
    officialVerify: officialVerify,
    rootRpid: rootRpid !== '' ? rootRpid : undefined,
    parentRpid: parentRpid !== '' ? parentRpid : undefined,
    dialogRpid: dialogRpid !== '' ? dialogRpid : undefined
  };
  if (subs.length > 0) {
    enrichCommentListReplyMentions(subs, [item]);
  }
  return item;
}

function registerGrpcEmotes(raw: GrpcReplyRaw): void {
  if (raw.emotes.length === 0) {
    return;
  }
  const pairs: Record<string, string> = {};
  const larges: string[] = [];
  let hasAny: boolean = false;
  for (let i = 0; i < raw.emotes.length; i++) {
    const em = raw.emotes[i];
    const token: string = em.text !== '' ? em.text : em.key;
    const finalUrl: string = em.url !== '' ? em.url : em.gifUrl;
    if (token !== '' && finalUrl !== '') {
      pairs[token] = finalUrl;
      hasAny = true;
      if (em.size >= 2) {
        larges.push(token);
      }
    }
  }
  if (hasAny) {
    BiliEmoteApi.registerMap(pairs, larges);
  }
}

function extractGrpcJumpMeta(raw: GrpcReplyRaw): CommentJumpExtractResult {
  let grpcGoods: boolean = raw.message.indexOf('gaoneng.bilibili.com/tetris') >= 0;
  const jumpUrlDict: Record<string, Object> = {};
  for (let i = 0; i < raw.urls.length; i++) {
    const u = raw.urls[i];
    if (u.goodsCmControl > 0 || u.goodsItemId > 0 || u.goodsPrefetchedCache.trim() !== '') {
      grpcGoods = true;
    }
    const extraRec: Record<string, Object> = {
      'goods_item_id': u.goodsItemId,
      'goods_cm_control': u.goodsCmControl,
      'goods_prefetched_cache': u.goodsPrefetchedCache,
      'is_word_search': u.isWordSearch
    };
    const entryRec: Record<string, Object> = {
      'title': u.title,
      'prefix_icon': u.prefixIcon,
      'app_url_schema': u.appUrlSchema,
      'pc_url': u.pcUrl,
      'icon_position': u.iconPosition > 0 ? String(u.iconPosition) : '',
      'extra': extraRec
    };
    if (u.matchOnce !== undefined) {
      entryRec['match_once'] = u.matchOnce;
    }
    jumpUrlDict[u.key] = entryRec;
  }
  const atNameDict: Record<string, Object> = {};
  for (let i = 0; i < raw.atMentions.length; i++) {
    const m = raw.atMentions[i];
    if (m.name !== '' && m.mid > 0) {
      atNameDict[m.name] = m.mid;
      BiliCommentApi.rememberMentionMid(m.name, m.mid);
    }
  }
  const contentWrap: Record<string, Object> = {
    'message': raw.message,
    'jump_url': jumpUrlDict,
    'at_name_to_mid': atNameDict
  };
  const extracted: CommentJumpExtractResult = extractCommentJumpMeta(contentWrap);
  return {
    isGoods: grpcGoods || extracted.isGoods,
    jumpLinks: extracted.jumpLinks
  };
}

function convertGrpcReplyObj(
  raw: GrpcReplyRaw,
  oid: string,
  type: number,
  isTop: boolean,
  upMidSet: Set<string>,
  includeSubs: boolean = true
): CommentItem | null {
  if (raw.rpid === '') {
    return null;
  }
  const grpcUname: string = raw.uname !== '' ? raw.uname : '用户';
  if (raw.mid > 0 && raw.uname !== '') {
    BiliCommentApi.rememberMentionMid(raw.uname, raw.mid);
  }
  registerGrpcEmotes(raw);
  const jumpMeta: CommentJumpExtractResult = extractGrpcJumpMeta(raw);
  const grpcPrefixName: string = extractReplyPrefixMentionName(raw.message);
  const grpcPrefixMid: number = grpcPrefixName !== ''
    ? BiliCommentApi.lookupCachedMentionMid(grpcPrefixName)
    : 0;
  const enrichedGrpcJumpLinks = enrichReplyPrefixMentionLink(
    jumpMeta.jumpLinks.length > 0 ? jumpMeta.jumpLinks : undefined,
    raw.message,
    raw.mid,
    grpcUname,
    grpcPrefixMid
  );
  const blockGoods: boolean = PrefsStore.settings().blockGoodsComment;
  const blockSoftAd: boolean = PrefsStore.settings().blockSoftAdComment;

  const subs: CommentItem[] = [];
  if (includeSubs && raw.subReplies.length > 0) {
    for (let i = 0; i < raw.subReplies.length && subs.length < 3; i++) {
      const subItem: CommentItem | null = convertGrpcReplyObj(raw.subReplies[i], oid, type, false, upMidSet, false);
      if (subItem !== null &&
        (!blockGoods || subItem.isGoods !== true) &&
        (!blockSoftAd || !isSoftAdText(subItem.content))) {
        subs.push(subItem);
      }
    }
  }

  const imgs: string[] = [];
  for (let i = 0; i < raw.pictures.length && imgs.length < 9; i++) {
    const src: string = raw.pictures[i];
    if (src !== '') {
      imgs.push(Format.imgUrl(src, 720));
    }
  }

  let cardUpLiked: boolean = false;
  for (let i = 0; i < raw.cardLabelTexts.length; i++) {
    if (raw.cardLabelTexts[i].indexOf('UP主觉得很赞') >= 0) {
      cardUpLiked = true;
      break;
    }
  }
  let subHasUpOwner: boolean = false;
  for (let i = 0; i < subs.length; i++) {
    if (subs[i].isUpOwner) {
      subHasUpOwner = true;
      break;
    }
  }

  const upLiked: boolean = raw.upLiked || cardUpLiked;
  const upReplied: boolean = raw.upReplied || raw.subReplyEntryText.indexOf('UP') >= 0 || subHasUpOwner;
  const chargedDesc: string = extractChargedCommentDesc(undefined, raw.chargedDesc, raw.cardLabelTexts);
  const isUpOwner: boolean = raw.midStr !== '' && upMidSet.has(raw.midStr);
  const rootRpid: string = (raw.rootRpid !== '' && raw.rootRpid !== '0') ? raw.rootRpid : '';
  const parentRpid: string = (raw.parentRpid !== '' && raw.parentRpid !== '0') ? raw.parentRpid : '';
  const dialogRpid: string = (raw.dialogRpid !== '' && raw.dialogRpid !== '0') ? raw.dialogRpid : '';

  const item: CommentItem = {
    rpid: raw.rpid,
    oid: oid,
    type: type,
    mid: raw.mid,
    uname: grpcUname,
    avatar: raw.avatar !== '' ? Format.avatarUrl(raw.avatar, 96) : '',
    level: raw.level,
    content: raw.message,
    likeCount: raw.likeCount,
    replyCount: raw.replyCount,
    isLiked: raw.action === 1,
    isDisliked: raw.action === 2,
    ctime: raw.ctime,
    location: raw.location,
    isTop: isTop || raw.isTop,
    isUpOwner: isUpOwner,
    subReplies: subs,
    isGoods: jumpMeta.isGoods,
    images: imgs,
    jumpLinks: enrichedGrpcJumpLinks,
    upLiked: upLiked,
    upReplied: upReplied,
    isCharged: chargedDesc !== '' ? true : undefined,
    chargedDesc: chargedDesc !== '' ? chargedDesc : undefined,
    sign: '',
    vipStatus: raw.vipStatus,
    officialVerify: normalizeOfficialVerifyType(raw.officialVerify),
    rootRpid: rootRpid !== '' ? rootRpid : undefined,
    parentRpid: parentRpid !== '' ? parentRpid : undefined,
    dialogRpid: dialogRpid !== '' ? dialogRpid : undefined
  };
  if (subs.length > 0) {
    enrichCommentListReplyMentions(subs, [item]);
  }
  return item;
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

export class BiliCommentApi {
  private static commentCursorMap: Map<string, CommentCursorState> = new Map<string, CommentCursorState>();
  private static commentMetaMap: Map<string, CommentFetchMeta> = new Map<string, CommentFetchMeta>();
  private static subReplyCursorMap: Map<string, SubReplyCursorState> = new Map<string, SubReplyCursorState>();
  private static mentionMidCache: Map<string, number> = new Map<string, number>();

  /** 缓存用户名到 UID 的精确映射（B 站昵称全局唯一，供输入框手打 @ 实时显蓝与发评回填零延迟复用） */
  static rememberMentionMid(rawUname: string, mid: number): void {
    const uname: string = normalizeMentionUname(rawUname);
    const safeMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    if (uname === '' || safeMid <= 0) {
      return;
    }
    BiliCommentApi.mentionMidCache.delete(uname);
    BiliCommentApi.mentionMidCache.set(uname, safeMid);
    while (BiliCommentApi.mentionMidCache.size > 400) {
      const first: IteratorResult<string> = BiliCommentApi.mentionMidCache.keys().next();
      if (first.done) {
        break;
      }
      BiliCommentApi.mentionMidCache.delete(first.value);
    }
  }

  /** 查询已缓存的精确用户名对应 UID（未命中返回 0） */
  static lookupCachedMentionMid(rawUname: string): number {
    const uname: string = normalizeMentionUname(rawUname);
    if (uname === '') {
      return 0;
    }
    const direct: number | undefined = BiliCommentApi.mentionMidCache.get(uname);
    if (direct !== undefined && direct > 0) {
      return direct;
    }
    const low: string = uname.toLowerCase();
    let matched: number = 0;
    BiliCommentApi.mentionMidCache.forEach((v: number, k: string) => {
      if (matched <= 0 && k.toLowerCase() === low && v > 0) {
        matched = v;
      }
    });
    return matched;
  }

  /**
   * 检索评论区可 @ 提及用户：
   * - 优先调用官方 `/x/polymer/web-dynamic/v1/mention/search`（空关键词返回常用联系人与关注列表，有关键词返回实时联想）；
   * - 有关键词且结果偏少时自动补充 WBI `search_type=bili_user`，支持 @ 全站任意用户（不局限于已关注）。
   */
  static async searchMentionUsers(keyword: string): Promise<CommentMentionUser[]> {
    const kw: string = keyword.trim();
    const out: CommentMentionUser[] = [];
    const seenMids: Set<number> = new Set<number>();
    const appendUser = (u: CommentMentionUser): void => {
      if (u.mid <= 0 || u.uname === '' || seenMids.has(u.mid)) {
        return;
      }
      seenMids.add(u.mid);
      BiliCommentApi.rememberMentionMid(u.uname, u.mid);
      out.push(u);
    };

    try {
      if (BiliHttp.hasLoginCookie()) {
        await BiliHttp.ensureBuvid();
        const params: Record<string, string> = {};
        if (kw !== '') {
          params['keyword'] = kw;
        }
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/mention/search',
          params,
          {
            'Referer': 'https://www.bilibili.com/',
            'Origin': 'https://www.bilibili.com'
          }
        );
        if (res.ok && res.raw !== null) {
          const parsed: CommentMentionUser[] = parseMentionSearchResponse(asObj(res.raw['data']));
          for (let i = 0; i < parsed.length; i++) {
            const p: CommentMentionUser = parsed[i];
            appendUser({
              mid: p.mid,
              uname: p.uname,
              face: p.face !== '' ? Format.avatarUrl(p.face, 96) : '',
              sign: p.sign,
              officialVerify: p.officialVerify,
              sourceTag: p.sourceTag
            });
          }
        }
      }
    } catch (_e) {
    }

    // 有搜索词且 mention/search 结果不足 5 人时，补充站内全量用户检索以支持 @ 未关注用户
    if (kw !== '' && out.length < 5) {
      try {
        const searchRes: HttpJsonResult = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/web-interface/wbi/search/type',
          {
            'search_type': 'bili_user',
            'keyword': kw,
            'page': '1',
            'page_size': '8'
          },
          {
            'Referer': 'https://search.bilibili.com/upuser?keyword=' + encodeURIComponent(kw),
            'Origin': 'https://search.bilibili.com'
          }
        );
        if (searchRes.ok && searchRes.raw !== null) {
          const dataObj: Record<string, Object> | null = asObj(searchRes.raw['data']);
          const resultArr = dataObj !== null ? dataObj['result'] : undefined;
          if (Array.isArray(resultArr)) {
            for (let i = 0; i < resultArr.length && out.length < 15; i++) {
              const row: Record<string, Object> | null = asObj(resultArr[i] as Object);
              if (row === null) {
                continue;
              }
              const mid: number = asNum(row['mid'], 0);
              const rawName: string = asStr(row['uname']).replace(/<[^>]+>/g, '').trim();
              if (mid <= 0 || rawName === '') {
                continue;
              }
              const rawPic: string = asStr(row['upic']).trim();
              const fans: number = asNum(row['fans'], 0);
              const ovObj: Record<string, Object> | null = asObj(row['official_verify']);
              const ovType: number = ovObj !== null ? normalizeOfficialVerifyType(asNum(ovObj['type'], -1)) : -1;
              appendUser({
                mid: mid,
                uname: rawName,
                face: rawPic !== '' ? Format.avatarUrl(rawPic, 96) : '',
                sign: fans > 0 ? ('粉丝 ' + Format.count(fans)) : asStr(row['usign']).trim(),
                officialVerify: ovType
              });
            }
          }
        }
      } catch (_e) {
      }
    }
    return out;
  }

  private static async resolvePostAtNameToMid(
    cleanMsg: string,
    provided?: Record<string, number>
  ): Promise<Record<string, number>> {
    const resolved: Record<string, number> = buildMentionAtNameToMidPayload(cleanMsg, provided);
    const unresolved: string[] = extractUnresolvedAtNamesFromDraft(cleanMsg, resolved);
    if (unresolved.length === 0) {
      return resolved;
    }
    let resolvedCount: number = Object.keys(resolved).length;
    const remoteQueue: string[] = [];
    for (let i = 0; i < unresolved.length && resolvedCount < 10; i++) {
      const name: string = unresolved[i];
      const cachedMid: number = BiliCommentApi.lookupCachedMentionMid(name);
      if (cachedMid > 0) {
        resolved[name] = cachedMid;
        resolvedCount += 1;
      } else if (remoteQueue.length < 5) {
        remoteQueue.push(name);
      }
    }
    for (let i = 0; i < remoteQueue.length && resolvedCount < 10; i++) {
      const targetName: string = remoteQueue[i];
      const targetLow: string = targetName.toLowerCase();
      try {
        const users: CommentMentionUser[] = await BiliCommentApi.searchMentionUsers(targetName);
        let exactMid: number = 0;
        let ciMid: number = 0;
        for (let j = 0; j < users.length; j++) {
          if (users[j].uname === targetName) {
            exactMid = users[j].mid;
            break;
          }
          if (ciMid <= 0 && users[j].uname.toLowerCase() === targetLow) {
            ciMid = users[j].mid;
          }
        }
        const hitMid: number = exactMid > 0 ? exactMid : ciMid;
        if (hitMid > 0) {
          resolved[targetName] = hitMid;
          resolvedCount += 1;
        }
      } catch (_e) {
      }
    }
    return resolved;
  }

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

  static getLastCommentFetchMeta(oid: string, type: number = 1, sort?: number): CommentFetchMeta {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0') {
      return BiliCommentApi.defaultCommentFetchMeta();
    }
    const baseKey: string = String(type) + '_' + effectiveOid;
    if (sort !== undefined) {
      const normMode: number = (sort === 2 || sort === 0) ? 2 : 3;
      const scopedFound: CommentFetchMeta | undefined = BiliCommentApi.commentMetaMap.get(baseKey + '_' + String(normMode));
      if (scopedFound !== undefined) {
        return scopedFound;
      }
    }
    const found: CommentFetchMeta | undefined = BiliCommentApi.commentMetaMap.get(baseKey);
    return found !== undefined ? found : BiliCommentApi.defaultCommentFetchMeta();
  }

  private static putCommentMeta(key: string, meta: CommentFetchMeta): void {
    BiliCommentApi.commentMetaMap.delete(key);
    BiliCommentApi.commentMetaMap.set(key, meta);
    while (BiliCommentApi.commentMetaMap.size > 80) {
      const first: IteratorResult<string> = BiliCommentApi.commentMetaMap.keys().next();
      if (first.done) {
        break;
      }
      BiliCommentApi.commentMetaMap.delete(first.value);
    }
  }

  private static putCommentMetaForMode(baseKey: string, mode: number, meta: CommentFetchMeta): void {
    BiliCommentApi.putCommentMeta(baseKey, meta);
    BiliCommentApi.putCommentMeta(baseKey + '_' + String(mode), meta);
  }

  private static putCommentCursor(key: string, state: CommentCursorState): void {
    BiliCommentApi.commentCursorMap.delete(key);
    BiliCommentApi.commentCursorMap.set(key, state);
    while (BiliCommentApi.commentCursorMap.size > 40) {
      const first: IteratorResult<string> = BiliCommentApi.commentCursorMap.keys().next();
      if (first.done) {
        break;
      }
      BiliCommentApi.commentCursorMap.delete(first.value);
    }
  }

  private static putSubReplyCursor(key: string, state: SubReplyCursorState): void {
    BiliCommentApi.subReplyCursorMap.delete(key);
    BiliCommentApi.subReplyCursorMap.set(key, state);
    while (BiliCommentApi.subReplyCursorMap.size > 40) {
      const first: IteratorResult<string> = BiliCommentApi.subReplyCursorMap.keys().next();
      if (first.done) {
        break;
      }
      BiliCommentApi.subReplyCursorMap.delete(first.value);
    }
  }

  /** 查询最近一次拉取指定楼中楼分页后是否仍有更多回复（支持热评游标、倒序尾页回退、gRPC 游标与正序分页）。 */
  static getLastSubCommentsHasMore(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0' || rootRpid.trim() === '') {
      return false;
    }
    const cfg = PrefsStore.settings();
    const effectiveSort: number = resolveEffectiveSubReplySort(
      cfg.subReplySortMode, cfg.subReplyTimeAsc, sortOverride
    );
    const channelTag: string = replyCursorChannelTag(BiliHttp.hasLoginCookie(), cfg.guestFullComments);
    const key: string = String(type) + '_' + effectiveOid + '_' + rootRpid + '_' + String(effectiveSort) + '_' + channelTag;
    const found: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(key);
    return found !== undefined ? found.hasMore : false;
  }

  /** 查询最近一次拉取指定楼中楼分页后是否仍有更早的回复（锚定中段打开时为 true）。 */
  static getLastSubCommentsHasPrev(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0' || rootRpid.trim() === '') {
      return false;
    }
    const cfg = PrefsStore.settings();
    const effectiveSort: number = resolveEffectiveSubReplySort(
      cfg.subReplySortMode, cfg.subReplyTimeAsc, sortOverride
    );
    const channelTag: string = replyCursorChannelTag(BiliHttp.hasLoginCookie(), cfg.guestFullComments);
    const key: string = String(type) + '_' + effectiveOid + '_' + rootRpid + '_' + String(effectiveSort) + '_' + channelTag;
    const found: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(key);
    return found !== undefined ? found.hasPrev : false;
  }

  /** 查询最近一次拉取指定楼中楼分页是否成功（用于区分全量被屏蔽过滤成空数组 vs 网络失败）。 */
  static getLastSubCommentsOk(
    oid: string,
    type: number,
    rootRpid: string,
    sortOverride?: number
  ): boolean {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0' || rootRpid.trim() === '') {
      return false;
    }
    const cfg = PrefsStore.settings();
    const effectiveSort: number = resolveEffectiveSubReplySort(
      cfg.subReplySortMode, cfg.subReplyTimeAsc, sortOverride
    );
    const channelTag: string = replyCursorChannelTag(BiliHttp.hasLoginCookie(), cfg.guestFullComments);
    const key: string = String(type) + '_' + effectiveOid + '_' + rootRpid + '_' + String(effectiveSort) + '_' + channelTag;
    const found: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(key);
    return found !== undefined ? found.ok : false;
  }

  private static isCommentClosedCode(code: number): boolean {
    return code === 12002 || code === 12061;
  }

  private static async postReplyGrpc(path: string, reqBytes: Uint8Array | null): Promise<GrpcTransportResult> {
    if (reqBytes === null) {
      return { ok: false, payload: null, bizCode: -400, errorMsg: '评论参数无效', closed: false };
    }
    const headers: Record<string, string> = buildReplyGrpcHeaders(BiliHttp.appBuvid());
    const framed: ArrayBuffer = frameGrpcPayload(reqBytes);
    const res: HttpBytesResult = await BiliHttp.postRawBytes(BILI_GRPC_BASE + path, framed, headers);
    const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
    if (st.grpcStatus > 0) {
      const closed: boolean = BiliCommentApi.isCommentClosedCode(st.bizCode);
      if (!closed) {
        DiagLog.record('NET', 'GRPC ' + path + ' st=' + String(st.grpcStatus) + ' code=' + String(st.bizCode));
      }
      return {
        ok: false,
        payload: null,
        bizCode: st.bizCode,
        errorMsg: st.message,
        closed: closed
      };
    }
    if (!res.ok || res.data === null || res.data.byteLength < 5) {
      DiagLog.record('NET', 'GRPC ' + path + ' http=' + String(res.statusCode) + ' empty');
      return {
        ok: false,
        payload: null,
        bizCode: res.statusCode !== 0 ? res.statusCode : -1,
        errorMsg: res.statusCode === 0 ? '网络连接异常' : ('HTTP ' + String(res.statusCode)),
        closed: false
      };
    }
    const unframed: GrpcUnframeResult = unframeGrpcPayload(res.data);
    if (!unframed.ok || unframed.payload === null) {
      DiagLog.record('NET', 'GRPC ' + path + ' unframe_fail ' + unframed.errorMsg);
      return {
        ok: false,
        payload: null,
        bizCode: -1,
        errorMsg: unframed.errorMsg,
        closed: false
      };
    }
    return {
      ok: true,
      payload: unframed.payload,
      bizCode: 0,
      errorMsg: '',
      closed: false
    };
  }

  private static buildGrpcUpMidSet(
    grpcUpMidStr: string,
    grpcUpMid: number,
    fallbackUpMid: number,
    extraUpMids?: number[]
  ): Set<string> {
    const out: Set<string> = buildUpMidSet(null, fallbackUpMid, extraUpMids);
    const g1: string = normalizeMidStr(grpcUpMidStr);
    if (g1 !== '') {
      out.add(g1);
    }
    const g2: string = normalizeMidStr(grpcUpMid);
    if (g2 !== '') {
      out.add(g2);
    }
    return out;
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
    const isUp: boolean = BiliCommentApi.isUpInteractedComment(c);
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
        if (!BiliCommentApi.isUpInteractedComment(c) && c.likeCount <= 2 && c.replyCount <= 2) {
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
        score: BiliCommentApi.computeCommentHotScore(normal[i], maxLike),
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
      return !BiliCommentApi.isUpInteractedComment(c) &&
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
    const hasLogin: boolean = BiliHttp.hasLoginCookie();
    const guestFullOn: boolean = PrefsStore.settings().guestFullComments;
    const useGuestGrpc: boolean = shouldUseGuestReplyGrpc(hasLogin, guestFullOn);
    const metaKey: string = String(type) + '_' + effectiveOid;
    const cursorKey: string = metaKey + '_' + String(mode) + '_' + replyCursorChannelTag(hasLogin, guestFullOn);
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
      lastFailMsg = BiliCommentApi.formatCommentError(res);
    };

    const tryGrpcMain = async (
      offsetStr: string,
      cursorNext: number,
      includeSeek: boolean,
      silentMode: boolean = false
    ): Promise<ParsedCommentPage | null> => {
      const reqBytes: Uint8Array | null = encodeMainListReq(
        effectiveOid,
        type,
        mode,
        offsetStr,
        includeSeek ? cleanSeekRpid : '',
        cursorNext
      );
      const tr: GrpcTransportResult = await BiliCommentApi.postReplyGrpc(BILI_GRPC_REPLY_MAIN_LIST, reqBytes);
      if (!tr.ok || tr.payload === null) {
        if (!silentMode) {
          if (tr.closed) {
            closedCode = tr.bizCode;
            closedMsg = tr.errorMsg;
          } else {
            lastFailCode = tr.bizCode !== 0 ? tr.bizCode : -1;
            lastFailMsg = tr.errorMsg !== '' ? tr.errorMsg : '评论加载失败';
          }
        }
        return null;
      }
      const decoded: GrpcMainListDecoded = decodeMainListReply(tr.payload);
      const detectedUpMid: number = decoded.upMid > 0 ? decoded.upMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = BiliCommentApi.buildGrpcUpMidSet(
        decoded.upMidStr, decoded.upMid, fallbackUpMid, extraUpMids
      );
      const out: CommentItem[] = [];
      const seen: Set<string> = new Set<string>();
      if (isFirstPage) {
        for (let i = 0; i < decoded.topReplies.length; i++) {
          const item: CommentItem | null = convertGrpcReplyObj(
            decoded.topReplies[i], effectiveOid, type, true, upMidSet, true
          );
          if (item !== null && !seen.has(item.rpid)) {
            seen.add(item.rpid);
            out.push(item);
          }
        }
      }
      for (let i = 0; i < decoded.replies.length; i++) {
        const item: CommentItem | null = convertGrpcReplyObj(
          decoded.replies[i], effectiveOid, type, false, upMidSet, true
        );
        if (item !== null && !seen.has(item.rpid)) {
          seen.add(item.rpid);
          out.push(item);
        }
      }
      return {
        items: out,
        detectedUpMid: detectedUpMid,
        serverTotal: decoded.serverTotal,
        rootCount: 0,
        isEnd: decoded.isEnd,
        nextOffset: decoded.nextOffset,
        nextCursor: decoded.nextCursor
      };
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
        if (BiliCommentApi.isCommentClosedCode(res.code)) {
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
      return BiliCommentApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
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
        if (BiliCommentApi.isCommentClosedCode(res.code)) {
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
      return BiliCommentApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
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
        if (BiliCommentApi.isCommentClosedCode(res.code)) {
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
      return BiliCommentApi.parseCommentPageData(data, effectiveOid, type, isFirstPage, fallbackUpMid, extraUpMids);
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
        if (BiliCommentApi.isCommentClosedCode(res.code)) {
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
      let parsed: ParsedCommentPage = BiliCommentApi.parseCommentPageData(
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
            parsed = BiliCommentApi.parseCommentPageData(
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
    let prevWsGrpcOffset: string = '';
    let prevWsGrpcCursor: number = 0;

    const hasNextCursorFor = (src: string, p: ParsedCommentPage, prev: CommentCursorState | undefined, curPn: number): boolean => {
      if (src === 'grpc_main' || src === 'wbi_main') {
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
      BiliCommentApi.commentCursorMap.delete(cursorKey);
      let silentEmptyFallback: ParsedCommentPage | null = null;

      // 0. 未登录且开启「未登录查看全部评论」时，优先走 B 站客户端 gRPC MainList（突破 Web 游客 3 条截断并支持全量分页）
      if (useGuestGrpc) {
        const pGrpc: ParsedCommentPage | null = await tryGrpcMain('', 0, true);
        if (closedCode !== 0) {
          AiCommentGuard.resetScopeStats(effectiveOid, type);
          BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
        if (pGrpc !== null && (pGrpc.items.length > 0 || pGrpc.serverTotal === 0)) {
          acceptedPage = pGrpc;
          acceptedSource = 'grpc_main';
        } else if (pGrpc !== null) {
          silentEmptyFallback = pGrpc;
        }
      }

      // 1a. 按热度（mode=3 且非 seek_rpid）优先走 WBI 经典热度游标通道（next=0，不带 pagination_str）：
      //     避免 B 站 Web pagination_str 个性化探索流对 ~55%~65% 主评论省略 replies 预览并混入冷启动低赞水评
      if (acceptedPage === null && shouldPreferWbiCursorForMainComments(mode, cleanSeekRpid, useGuestGrpc)) {
        const pWbiCur: ParsedCommentPage | null = await tryWbiCursorMain(0, false);
        if (closedCode !== 0) {
          AiCommentGuard.resetScopeStats(effectiveOid, type);
          BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
        if (pWbiCur !== null && (pWbiCur.items.length > 0 || pWbiCur.serverTotal === 0)) {
          acceptedPage = pWbiCur;
          acceptedSource = resolveWbiCursorInitialSource(pWbiCur.nextCursor, pWbiCur.nextOffset);
        } else if (pWbiCur !== null && silentEmptyFallback === null) {
          silentEmptyFallback = pWbiCur;
        }
      }

      // 1. 按时间排序、评论定位或经典热度游标异常时，走 WBI 签名 pagination_str 主评论接口
      if (acceptedPage === null) {
        const pWbi: ParsedCommentPage | null = await tryWbiMain('', true);
        if (closedCode !== 0) {
          AiCommentGuard.resetScopeStats(effectiveOid, type);
          BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
        } else if (pWbi !== null && silentEmptyFallback === null) {
          silentEmptyFallback = pWbi;
        }
      }

      // 1b. 按热度（mode=3）降级走 pagination_str 时，若检测到冷启动低赞污染或楼中楼预览批量缺失，补拉经典热度游标融合去重
      //     （未登录 gRPC 通道严禁混入 Web 游客 3 条截断游标）
      if (mode === 3 && cleanSeekRpid === '' && acceptedPage !== null &&
        acceptedSource !== 'grpc_main' && acceptedSource !== 'wbi_cursor' &&
        (BiliCommentApi.isHotPageColdStartPolluted(acceptedPage) || isHotPageSubPreviewDepleted(acceptedPage.items))) {
        let pClassic: ParsedCommentPage | null = await tryWbiCursorMain(0, false);
        if (pClassic === null || pClassic.items.length === 0) {
          pClassic = await tryCursorMain(0);
        }
        if (pClassic !== null && pClassic.items.length > 0) {
          const mergedItems: CommentItem[] = mergeCommentListsPreferringSubReplies(pClassic.items, acceptedPage.items);
          const adoptClassicPaging: boolean = !pClassic.isEnd && pClassic.nextCursor > 0;
          const keepWbiPaging: boolean = !adoptClassicPaging && !acceptedPage.isEnd && acceptedPage.nextOffset !== '';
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
          BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
          BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
      const prevCursor: CommentCursorState | undefined = BiliCommentApi.commentCursorMap.get(cursorKey);
      if (prevCursor !== undefined && prevCursor.isEnd) {
        const prevMeta: CommentFetchMeta = BiliCommentApi.getLastCommentFetchMeta(effectiveOid, type, mode);
        BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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
      prevWsGrpcOffset = prevCursor !== undefined ? (prevCursor.wsGrpcOffset ?? '') : '';
      prevWsGrpcCursor = prevCursor !== undefined ? (prevCursor.wsGrpcCursor ?? 0) : 0;
      let curCursor: CommentCursorState | undefined = prevCursor;
      effectivePageNum = prevCursor !== undefined ? (prevCursor.pageNum + 1) : Math.max(2, page);

      // 注意：B 站 /x/v2/reply/wbi/main 在按热度（mode=3）下通过服务端 session_id 推进翻页，
      // 连续多页返回完全相同的 next_offset 是正常现象，绝不能按“游标字符串相同”误判结束；
      // 仅根据 is_end、无可用游标或连续无新 rpid 判停，并在遇到中间空页/全重复页时自动续拉最多 2 跳。
      const maxHops: number = 3;
      for (let hop = 0; hop < maxHops; hop++) {
        let hopPage: ParsedCommentPage | null = null;
        let hopSource: string = '';
        if (curCursor !== undefined && curCursor.source === 'grpc_main' &&
          (curCursor.nextOffset !== '' || curCursor.nextCursor > 0)) {
          const pGrpc: ParsedCommentPage | null = await tryGrpcMain(
            curCursor.nextOffset, curCursor.nextCursor, false
          );
          if (pGrpc !== null) {
            hopPage = pGrpc;
            hopSource = 'grpc_main';
          }
        } else if (curCursor !== undefined && (curCursor.source === 'wbi_main' || (curCursor.source === 'wbi_cursor' && curCursor.nextCursor <= 0)) && curCursor.nextOffset !== '') {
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
      const prevMeta: CommentFetchMeta = BiliCommentApi.getLastCommentFetchMeta(effectiveOid, type, mode);
      BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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

    // 已登录 Web 评论接口若未下发 word_search 蓝字搜索词，按 rpid 从客户端 gRPC MainList 无感补全，
    // 严格保留主通道登录态（点赞/点踩 action、排序与分页游标），补全异常静默降级绝不阻断评论展示。
    let nextWsGrpcOffset: string = prevWsGrpcOffset;
    let nextWsGrpcCursor: number = prevWsGrpcCursor;
    if (shouldEnrichWordSearchViaGrpc(
      hasLogin,
      acceptedSource,
      PrefsStore.settings().commentWordSearch,
      acceptedPage.items
    )) {
      if (isFirstPage || prevWsGrpcOffset !== '' || prevWsGrpcCursor > 0) {
        try {
          const wsDonor: ParsedCommentPage | null = await tryGrpcMain(
            isFirstPage ? '' : prevWsGrpcOffset,
            isFirstPage ? 0 : prevWsGrpcCursor,
            isFirstPage && cleanSeekRpid !== '',
            true
          );
          if (wsDonor !== null) {
            if (wsDonor.items.length > 0) {
              mergeWordSearchLinksByRpid(acceptedPage.items, wsDonor.items);
            }
            nextWsGrpcOffset = wsDonor.nextOffset;
            nextWsGrpcCursor = wsDonor.nextCursor;
          }
        } catch (_wsErr) {
        }
      }
    }

    let preparedItems: CommentItem[] = acceptedPage.items;
    let nextDeferredHot: CommentItem[] = [];
    if (mode === 3 && cleanSeekRpid === '') {
      const ranked: HotRankResult = BiliCommentApi.rankHotCommentsPage(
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

    BiliCommentApi.putCommentCursor(cursorKey, {
      source: acceptedSource,
      nextOffset: acceptedPage.nextOffset,
      nextCursor: acceptedPage.nextCursor,
      isEnd: nextIsEnd,
      seenRpids: seenRpids,
      staleStreak: staleStreak,
      pageNum: effectivePageNum,
      deferredHotItems: nextDeferredHot,
      wsGrpcOffset: nextWsGrpcOffset,
      wsGrpcCursor: nextWsGrpcCursor
    });

    enrichCommentListReplyMentions(preparedItems);
    const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(
      preparedItems, acceptedPage.detectedUpMid, false
    );
    AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, isFirstPage);
    const prevMeta2: CommentFetchMeta = BiliCommentApi.getLastCommentFetchMeta(effectiveOid, type, mode);
    BiliCommentApi.putCommentMetaForMode(metaKey, mode, {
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

    const finalizeThread = (
      rootItem: CommentItem,
      subItems: CommentItem[],
      detectedUpMid: number,
      totalCnt: number,
      hasMoreSubs: boolean,
      hasPrevSubs: boolean = false
    ): CommentThreadResult => {
      if (HomeFilterEngine.isCommentBlockedByLocalUser(rootItem)) {
        return {
          ok: false,
          root: null,
          replies: [],
          totalCount: 0,
          hasMore: false,
          hasPrev: false,
          errorMsg: '该评论作者已在本地黑名单中'
        };
      }
      const cleanRootList: CommentItem[] = HomeFilterEngine.filterLocalBlockedComments([rootItem]);
      const cleanRoot: CommentItem = cleanRootList.length > 0 ? cleanRootList[0] : rootItem;
      enrichCommentListReplyMentions(subItems, [cleanRoot]);
      const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(subItems, detectedUpMid, true);
      AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
      const dropped: number = Math.max(0, subItems.length - outcome.items.length);
      const nextTotal: number = dropped > 0 && totalCnt > 0
        ? Math.max(outcome.items.length, totalCnt - dropped)
        : Math.max(totalCnt, outcome.items.length);
      return {
        ok: true,
        root: cleanRoot,
        replies: outcome.items,
        totalCount: nextTotal,
        hasMore: hasMoreSubs,
        hasPrev: hasPrevSubs,
        errorMsg: ''
      };
    };

    const tryDetailApi = async (rId: string, anchorId: string): Promise<CommentThreadResult | null> => {
      const params: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'root': rId,
        'mode': '2',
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
      const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
      const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
      const rootObj: Record<string, Object> | null = asObj(data['root']);
      const rootItem: CommentItem | null = rootObj !== null ? parseCommentObj(rootObj, effectiveOid, type, false, upMidSet) : null;
      if (rootItem === null) {
        return null;
      }
      const subItems: CommentItem[] = parseReplyArray(rootObj !== null ? rootObj['replies'] : undefined, upMidSet);
      const cursorObj: Record<string, Object> | null = asObj(data['cursor']);
      const nextVal: number = cursorObj !== null ? asNum(cursorObj['next'], 0) : 0;
      const prevVal: number = cursorObj !== null ? asNum(cursorObj['prev'], 0) : 0;
      const isEnd: boolean = cursorObj !== null ? (cursorObj['is_end'] === true) : (nextVal <= 0);
      const isBegin: boolean = cursorObj !== null ? (cursorObj['is_begin'] === true || prevVal <= 0) : true;
      const hasMoreSubs: boolean = !isEnd && nextVal > 0 && subItems.length > 0;
      const hasPrevSubs: boolean = !isBegin && prevVal > 0 && subItems.length > 0;
      const channelTag: string = replyCursorChannelTag(BiliHttp.hasLoginCookie(), PrefsStore.settings().guestFullComments);
      const seedCursorKey: string = String(type) + '_' + effectiveOid + '_' + rootItem.rpid + '_0_' + channelTag;
      BiliCommentApi.putSubReplyCursor(seedCursorKey, {
        sortMode: 0,
        detailMode: true,
        detailApiMode: 2,
        detailNext: hasMoreSubs ? nextVal : 0,
        detailPrev: hasPrevSubs ? prevVal : 0,
        reverseNextPn: 0,
        grpcMode: false,
        grpcOffset: '',
        grpcPrevOffset: '',
        hasMore: hasMoreSubs,
        hasPrev: hasPrevSubs,
        ok: true
      });
      const totalCnt: number = Math.max(rootItem.replyCount, subItems.length);
      return finalizeThread(rootItem, subItems, detectedUpMid, totalCnt, hasMoreSubs, hasPrevSubs);
    };

    // 0. 未登录且开启「未登录查看全部评论」时，优先走 gRPC DetailList 锚定根评论与目标子回复（有目标 rpid 时必用 mode=2）
    const threadHasLogin: boolean = BiliHttp.hasLoginCookie();
    const threadGuestFull: boolean = PrefsStore.settings().guestFullComments;
    if (shouldUseGuestReplyGrpc(threadHasLogin, threadGuestFull)) {
      const anchorForGrpc: string = (cleanTarget !== '' && cleanTarget !== seedRoot) ? cleanTarget : '';
      const grpcReqMode: number = anchorForGrpc !== '' ? 2 : 3;
      const reqBytes: Uint8Array | null = encodeDetailListReq(
        effectiveOid, type, seedRoot, grpcReqMode, '', anchorForGrpc, 0
      );
      const tr: GrpcTransportResult = await BiliCommentApi.postReplyGrpc(BILI_GRPC_REPLY_DETAIL_LIST, reqBytes);
      if (tr.ok && tr.payload !== null) {
        const decoded: GrpcDetailListDecoded = decodeDetailListReply(tr.payload);
        if (decoded.root !== null) {
          const detectedUpMid: number = decoded.upMid > 0 ? decoded.upMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
          const upMidSet: Set<string> = BiliCommentApi.buildGrpcUpMidSet(
            decoded.upMidStr, decoded.upMid, fallbackUpMid, extraUpMids
          );
          const rootItem: CommentItem | null = convertGrpcReplyObj(
            decoded.root, effectiveOid, type, false, upMidSet, false
          );
          if (rootItem !== null) {
            const subItems: CommentItem[] = [];
            const subSeen: Set<string> = new Set<string>();
            for (let i = 0; i < decoded.replies.length; i++) {
              const sub: CommentItem | null = convertGrpcReplyObj(
                decoded.replies[i], effectiveOid, type, false, upMidSet, false
              );
              if (sub !== null && !subSeen.has(sub.rpid)) {
                subSeen.add(sub.rpid);
                subItems.push(sub);
              }
            }
            const totalCnt: number = Math.max(rootItem.replyCount, subItems.length);
            const hasMoreSubs: boolean = !decoded.isEnd && decoded.nextOffset !== '' && subItems.length > 0;
            const hasPrevSubs: boolean = !decoded.isBegin && decoded.prevOffset !== '' && subItems.length > 0;
            if (hasMoreSubs || hasPrevSubs) {
              const channelTag: string = replyCursorChannelTag(threadHasLogin, threadGuestFull);
              const seedCursorKey: string = String(type) + '_' + effectiveOid + '_' + rootItem.rpid + '_0_' + channelTag;
              BiliCommentApi.putSubReplyCursor(seedCursorKey, {
                sortMode: 0,
                detailMode: false,
                detailApiMode: 0,
                detailNext: 0,
                detailPrev: 0,
                reverseNextPn: 0,
                grpcMode: true,
                grpcOffset: hasMoreSubs ? decoded.nextOffset : '',
                grpcPrevOffset: hasPrevSubs ? decoded.prevOffset : '',
                hasMore: hasMoreSubs,
                hasPrev: hasPrevSubs,
                ok: true
              });
            }
            return finalizeThread(rootItem, subItems, detectedUpMid, totalCnt, hasMoreSubs, hasPrevSubs);
          }
        }
      }
    }

    // 1. 若明确是楼中楼子回复，优先走 /x/v2/reply/detail + rpid 直接锚定目标子评论附近 20 条
    if (cleanRoot !== '' && cleanTarget !== '' && cleanTarget !== cleanRoot) {
      const detailRes: CommentThreadResult | null = await tryDetailApi(cleanRoot, cleanTarget);
      if (detailRes !== null && (!detailRes.ok || hasRpid(detailRes.replies, cleanTarget) || detailRes.replies.length > 0 || detailRes.totalCount === 0)) {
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
        const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
        const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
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
          return finalizeThread(rootItem, subItems, detectedUpMid, totalCnt, totalCnt > subItems.length);
        }
      }
    } else {
      if (replyRes.code === 12022) {
        lastErrMsg = '该评论可能已被删除';
      } else if (BiliCommentApi.isCommentClosedCode(replyRes.code)) {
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
        const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
        const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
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
            return finalizeThread(
              rootItem,
              previewSubs,
              detectedUpMid,
              Math.max(rootItem.replyCount, previewSubs.length),
              rootItem.replyCount > previewSubs.length
            );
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
    extraUpMids?: number[],
    sortOverride?: number,
    anchorRpid: string = ''
  ): Promise<CommentItem[]> {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0' || rootRpid.trim() === '') {
      return [];
    }
    await BiliHttp.ensureBuvid();
    const cfg = PrefsStore.settings();
    const subSort: number = resolveEffectiveSubReplySort(
      cfg.subReplySortMode, cfg.subReplyTimeAsc, sortOverride
    );
    const pageSize: number = 20;
    const hasLogin: boolean = BiliHttp.hasLoginCookie();
    const useGuestGrpc: boolean = shouldUseGuestReplyGrpc(hasLogin, cfg.guestFullComments);
    const cursorKey: string = String(type) + '_' + effectiveOid + '_' + rootRpid + '_' + String(subSort) + '_' +
      replyCursorChannelTag(hasLogin, cfg.guestFullComments);
    const cleanAnchor: string = anchorRpid.trim();
    const isAnchoredFirstPage: boolean = page <= 1 && cleanAnchor !== '' && cleanAnchor !== rootRpid.trim();

    const fetchReplyPage = async (pnNum: number): Promise<ParsedSubReplyPage | null> => {
      const reqParams: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'root': rootRpid,
        'pn': String(Math.max(1, pnNum)),
        'ps': String(pageSize)
      };
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply/reply',
        reqParams
      );
      if (!res.ok || res.raw === null) {
        return null;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      if (data === null) {
        return null;
      }
      const upperObj: Record<string, Object> | null = asObj(data['upper']);
      const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
      const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
      const pageObj: Record<string, Object> | null = asObj(data['page']);
      const totalCount: number = pageObj !== null ? asNum(pageObj['count'], 0) : 0;
      const replies = data['replies'];
      const out: CommentItem[] = [];
      if (Array.isArray(replies)) {
        for (let i = 0; i < replies.length; i++) {
          const obj: Record<string, Object> | null = asObj(replies[i] as Object);
          if (obj !== null) {
            const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
            if (parsed !== null) {
              out.push(parsed);
            }
          }
        }
      }
      return {
        items: out,
        detectedUpMid: detectedUpMid,
        totalCount: totalCount > 0 ? totalCount : out.length
      };
    };

    const fetchDetailPage = async (
      apiMode: number,
      nextCursor: number,
      prevCursor: number = 0,
      anchorId: string = ''
    ): Promise<ParsedDetailPage | null> => {
      const reqParams: Record<string, string> = {
        'type': String(type),
        'oid': effectiveOid,
        'root': rootRpid,
        'mode': String(apiMode),
        'ps': String(pageSize)
      };
      if (anchorId !== '' && anchorId !== rootRpid.trim()) {
        reqParams['rpid'] = anchorId;
      } else if (prevCursor > 0) {
        reqParams['prev'] = String(prevCursor);
      } else if (nextCursor > 0) {
        reqParams['next'] = String(nextCursor);
      }
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply/detail',
        reqParams
      );
      if (!res.ok || res.raw === null) {
        return null;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const rootObj: Record<string, Object> | null = data !== null ? asObj(data['root']) : null;
      if (data === null || rootObj === null) {
        return null;
      }
      const upperObj: Record<string, Object> | null = asObj(data['upper']);
      const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
      const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
      const rootMemberObj: Record<string, Object> | null = asObj(rootObj['member']);
      if (rootMemberObj !== null) {
        BiliCommentApi.rememberMentionMid(asStr(rootMemberObj['uname']), asNum(rootMemberObj['mid']));
      }
      const rawReplies = rootObj['replies'];
      const out: CommentItem[] = [];
      if (Array.isArray(rawReplies)) {
        for (let i = 0; i < rawReplies.length; i++) {
          const obj: Record<string, Object> | null = asObj(rawReplies[i] as Object);
          if (obj !== null) {
            const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
            if (parsed !== null) {
              out.push(parsed);
            }
          }
        }
      }
      const cursorObj: Record<string, Object> | null = asObj(data['cursor']);
      const nextVal: number = cursorObj !== null ? asNum(cursorObj['next'], 0) : 0;
      const prevVal: number = cursorObj !== null ? asNum(cursorObj['prev'], 0) : 0;
      const isEnd: boolean = cursorObj !== null ? (cursorObj['is_end'] === true) : true;
      const isBegin: boolean = cursorObj !== null ? (cursorObj['is_begin'] === true || prevVal <= 0) : true;
      const rootRcount: number = asNum(rootObj['rcount'], 0);
      if (nextCursor <= 0 && prevCursor <= 0 && out.length === 0 && rootRcount > 0) {
        return null;
      }
      return {
        items: out,
        detectedUpMid: detectedUpMid,
        nextVal: nextVal,
        prevVal: prevVal,
        isBegin: isBegin,
        isEnd: isEnd
      };
    };

    const finalize = (rawItems: CommentItem[], detectedUpMid: number): CommentItem[] => {
      enrichCommentListReplyMentions(rawItems);
      const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(rawItems, detectedUpMid, true);
      AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
      return outcome.items;
    };

    // 0. 未登录且开启「未登录查看全部评论」时，优先走 gRPC DetailList（突破 Web 游客楼中楼第 2 页为空限制，并原生支持 rpid 锚定）
    if (useGuestGrpc) {
      const grpcMode: number = isAnchoredFirstPage ? 2 : (subSort === SUB_REPLY_SORT_HOT ? 3 : 2);
      const runGrpcSubPage = async (
        offsetStr: string,
        anchorForReq: string,
        keepPrevOffset: string,
        keepHasPrev: boolean
      ): Promise<CommentItem[] | null> => {
        const reqBytes: Uint8Array | null = encodeDetailListReq(
          effectiveOid, type, rootRpid, grpcMode, offsetStr, anchorForReq, 0
        );
        const tr: GrpcTransportResult = await BiliCommentApi.postReplyGrpc(BILI_GRPC_REPLY_DETAIL_LIST, reqBytes);
        if (!tr.ok || tr.payload === null) {
          return null;
        }
        const decoded: GrpcDetailListDecoded = decodeDetailListReply(tr.payload);
        const detectedUpMid: number = decoded.upMid > 0 ? decoded.upMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
        const upMidSet: Set<string> = BiliCommentApi.buildGrpcUpMidSet(
          decoded.upMidStr, decoded.upMid, fallbackUpMid, extraUpMids
        );
        const rawList: CommentItem[] = [];
        for (let i = 0; i < decoded.replies.length; i++) {
          const parsed: CommentItem | null = convertGrpcReplyObj(
            decoded.replies[i], effectiveOid, type, false, upMidSet, false
          );
          if (parsed !== null) {
            rawList.push(parsed);
          }
        }
        if (anchorForReq !== '' && rawList.length === 0) {
          return null;
        }
        const orderedList: CommentItem[] = (!isAnchoredFirstPage &&
          (subSort === SUB_REPLY_SORT_TIME_DESC || subSort === SUB_REPLY_SORT_TIME_ASC))
          ? sortSubRepliesLocal(rawList, subSort)
          : rawList;
        const nextOff: string = decoded.nextOffset;
        const hasMore: boolean = !decoded.isEnd && nextOff !== '' && nextOff !== offsetStr && rawList.length > 0;
        const nextHasPrev: boolean = anchorForReq !== ''
          ? (!decoded.isBegin && decoded.prevOffset !== '' && rawList.length > 0)
          : keepHasPrev;
        const nextPrevOff: string = anchorForReq !== ''
          ? (nextHasPrev ? decoded.prevOffset : '')
          : keepPrevOffset;
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort,
          detailMode: false,
          detailApiMode: 0,
          detailNext: 0,
          detailPrev: 0,
          reverseNextPn: 0,
          grpcMode: true,
          grpcOffset: hasMore ? nextOff : '',
          grpcPrevOffset: nextPrevOff,
          hasMore: hasMore,
          hasPrev: nextHasPrev,
          ok: true
        });
        return finalize(orderedList, detectedUpMid);
      };

      if (page <= 1) {
        const firstGrpcSubs: CommentItem[] | null = await runGrpcSubPage(
          '', isAnchoredFirstPage ? cleanAnchor : '', '', false
        );
        if (firstGrpcSubs !== null) {
          return firstGrpcSubs;
        }
      } else {
        const prevGrpc: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(cursorKey);
        if (prevGrpc !== undefined && prevGrpc.grpcMode) {
          if (!prevGrpc.hasMore || prevGrpc.grpcOffset === '') {
            return [];
          }
          const nextGrpcSubs: CommentItem[] | null = await runGrpcSubPage(
            prevGrpc.grpcOffset, '', prevGrpc.grpcPrevOffset, prevGrpc.hasPrev
          );
          if (nextGrpcSubs !== null) {
            return nextGrpcSubs;
          }
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort,
            detailMode: false,
            detailApiMode: 0,
            detailNext: 0,
            detailPrev: 0,
            reverseNextPn: 0,
            grpcMode: true,
            grpcOffset: '',
            grpcPrevOffset: prevGrpc.grpcPrevOffset,
            hasMore: false,
            hasPrev: prevGrpc.hasPrev,
            ok: false
          });
          return [];
        }
      }
    }

    // 0.5 锚定点击子回复首屏：直连 /x/v2/reply/detail?mode=2&rpid=... 拉取目标回复上下 40 条上下文窗口并记录双向游标
    if (isAnchoredFirstPage) {
      const anchoredPage: ParsedDetailPage | null = await fetchDetailPage(2, 0, 0, cleanAnchor);
      if (anchoredPage !== null && anchoredPage.items.length > 0) {
        const hasMore: boolean = !anchoredPage.isEnd && anchoredPage.nextVal > 0;
        const hasPrev: boolean = !anchoredPage.isBegin && anchoredPage.prevVal > 0;
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort,
          detailMode: true,
          detailApiMode: 2,
          detailNext: hasMore ? anchoredPage.nextVal : 0,
          detailPrev: hasPrev ? anchoredPage.prevVal : 0,
          reverseNextPn: 0,
          grpcMode: false,
          grpcOffset: '',
          grpcPrevOffset: '',
          hasMore: hasMore,
          hasPrev: hasPrev,
          ok: true
        });
        return finalize(anchoredPage.items, anchoredPage.detectedUpMid);
      }
    }

    // 1. 按热度优先：优先走 /x/v2/reply/detail?mode=3 获取服务端真实热度分页，异常时回退 /x/v2/reply/reply 页内按赞排
    if (subSort === SUB_REPLY_SORT_HOT) {
      if (page <= 1) {
        const dPage: ParsedDetailPage | null = await fetchDetailPage(3, 0);
        if (dPage !== null) {
          const hasMore: boolean = !dPage.isEnd && dPage.nextVal > 0 && dPage.items.length > 0;
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort,
            detailMode: true,
            detailApiMode: 3,
            detailNext: dPage.nextVal,
            detailPrev: 0,
            reverseNextPn: 0,
            grpcMode: false,
            grpcOffset: '',
            grpcPrevOffset: '',
            hasMore: hasMore,
            hasPrev: false,
            ok: true
          });
          return finalize(dPage.items, dPage.detectedUpMid);
        }
      } else {
        const prev: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(cursorKey);
        if (prev !== undefined && prev.detailMode) {
          if (!prev.hasMore || prev.detailNext <= 0) {
            return [];
          }
          const dNext: ParsedDetailPage | null = await fetchDetailPage(3, prev.detailNext);
          if (dNext === null) {
            BiliCommentApi.putSubReplyCursor(cursorKey, {
              sortMode: subSort,
              detailMode: true,
              detailApiMode: 3,
              detailNext: 0,
              detailPrev: 0,
              reverseNextPn: 0,
              grpcMode: false,
              grpcOffset: '',
              grpcPrevOffset: '',
              hasMore: false,
              hasPrev: false,
              ok: false
            });
            return [];
          }
          const hasMore: boolean = !dNext.isEnd && dNext.nextVal > 0 && dNext.nextVal !== prev.detailNext && dNext.items.length > 0;
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort,
            detailMode: true,
            detailApiMode: 3,
            detailNext: dNext.nextVal,
            detailPrev: 0,
            reverseNextPn: 0,
            grpcMode: false,
            grpcOffset: '',
            grpcPrevOffset: '',
            hasMore: hasMore,
            hasPrev: false,
            ok: true
          });
          return finalize(dNext.items, dNext.detectedUpMid);
        }
      }
      const fallbackHot: ParsedSubReplyPage | null = await fetchReplyPage(page);
      if (fallbackHot === null) {
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: false
        });
        return [];
      }
      const sortedHot: CommentItem[] = sortSubRepliesLocal(fallbackHot.items, SUB_REPLY_SORT_HOT);
      const hotHasMore: boolean = sortedHot.length > 0 && (fallbackHot.totalCount > 0 ? (page * pageSize < fallbackHot.totalCount) : sortedHot.length >= pageSize);
      BiliCommentApi.putSubReplyCursor(cursorKey, {
        sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: hotHasMore, hasPrev: false, ok: true
      });
      return finalize(sortedHot, fallbackHot.detectedUpMid);
    }

    // 1.5 锚定窗口向下续翻：保留顶部 prev 游标不变，沿 detail?mode=2&next=... 顺延拉取后续回复
    if (page > 1 && subSort !== SUB_REPLY_SORT_TIME_DESC) {
      const prevDet: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(cursorKey);
      if (prevDet !== undefined && prevDet.detailMode) {
        if (!prevDet.hasMore || prevDet.detailNext <= 0) {
          return [];
        }
        const apiMode: number = prevDet.detailApiMode > 0 ? prevDet.detailApiMode : 2;
        const dNext: ParsedDetailPage | null = await fetchDetailPage(apiMode, prevDet.detailNext);
        if (dNext === null) {
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort,
            detailMode: true,
            detailApiMode: apiMode,
            detailNext: 0,
            detailPrev: prevDet.detailPrev,
            reverseNextPn: 0,
            grpcMode: false,
            grpcOffset: '',
            grpcPrevOffset: '',
            hasMore: false,
            hasPrev: prevDet.hasPrev,
            ok: false
          });
          return [];
        }
        const hasMore: boolean = !dNext.isEnd && dNext.nextVal > 0 && dNext.nextVal !== prevDet.detailNext && dNext.items.length > 0;
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort,
          detailMode: true,
          detailApiMode: apiMode,
          detailNext: hasMore ? dNext.nextVal : 0,
          detailPrev: prevDet.detailPrev,
          reverseNextPn: 0,
          grpcMode: false,
          grpcOffset: '',
          grpcPrevOffset: '',
          hasMore: hasMore,
          hasPrev: prevDet.hasPrev,
          ok: true
        });
        return finalize(dNext.items, dNext.detectedUpMid);
      }
    }

    // 2. 按时间最新（降序）：/x/v2/reply/reply 服务端恒按时间正序分页，需从尾页倒数拉取并页内倒序，消除锯齿乱序
    if (subSort === SUB_REPLY_SORT_TIME_DESC) {
      if (page <= 1) {
        const p1: ParsedSubReplyPage | null = await fetchReplyPage(1);
        if (p1 === null) {
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: false
          });
          return [];
        }
        const plan: SubReplyReversePagePlan = computeReverseSubReplyPagePlan(p1.totalCount, pageSize, 1);
        if (plan.totalPages <= 1) {
          const sortedSingle: CommentItem[] = sortSubRepliesLocal(p1.items, SUB_REPLY_SORT_TIME_DESC);
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: true
          });
          return finalize(sortedSingle, p1.detectedUpMid);
        }
        const pTail: ParsedSubReplyPage | null = await fetchReplyPage(plan.targetPn);
        let combined: CommentItem[] = pTail !== null ? sortSubRepliesLocal(pTail.items, SUB_REPLY_SORT_TIME_DESC) : [];
        let nextPn: number = plan.targetPn - 1;
        let upMid: number = (pTail !== null && pTail.detectedUpMid > 0) ? pTail.detectedUpMid : p1.detectedUpMid;
        // 尾页不足 10 条时自动补拉前一页；若因大量删评出现连续空尾页，有界向前多探测至多 2 页避免跳页或首屏空白
        let extraProbes: number = 0;
        while (nextPn >= 1 && ((combined.length === 0 && extraProbes < 2) || (combined.length > 0 && combined.length < 10 && extraProbes < 1))) {
          if (nextPn === 1) {
            combined = mergeUniqueComments(combined, sortSubRepliesLocal(p1.items, SUB_REPLY_SORT_TIME_DESC)).merged;
            nextPn = 0;
            break;
          }
          const pPrev: ParsedSubReplyPage | null = await fetchReplyPage(nextPn);
          if (pPrev !== null) {
            if (pPrev.detectedUpMid > 0) {
              upMid = pPrev.detectedUpMid;
            }
            if (pPrev.items.length > 0) {
              combined = mergeUniqueComments(combined, sortSubRepliesLocal(pPrev.items, SUB_REPLY_SORT_TIME_DESC)).merged;
            }
          }
          nextPn -= 1;
          extraProbes += 1;
        }
        if (combined.length === 0 && p1.items.length > 0) {
          combined = sortSubRepliesLocal(p1.items, SUB_REPLY_SORT_TIME_DESC);
          nextPn = 0;
        }
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: nextPn, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: nextPn >= 1, hasPrev: false, ok: true
        });
        return finalize(combined, upMid);
      }
      const prevDesc: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(cursorKey);
      let targetPn: number = 0;
      if (prevDesc !== undefined) {
        if (!prevDesc.hasMore || prevDesc.reverseNextPn < 1) {
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: true
          });
          return [];
        }
        targetPn = prevDesc.reverseNextPn;
      } else {
        // 冷启动/游标失效兜底：即使旧调用方绕过首屏直接请求 page > 1，也按总页数恢复倒序目标页码
        const probeP1: ParsedSubReplyPage | null = await fetchReplyPage(1);
        if (probeP1 === null) {
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: false
          });
          return [];
        }
        const recoveredPlan: SubReplyReversePagePlan = computeReverseSubReplyPagePlan(probeP1.totalCount, pageSize, page);
        targetPn = recoveredPlan.targetPn;
        if (targetPn < 1) {
          BiliCommentApi.putSubReplyCursor(cursorKey, {
            sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: true
          });
          return [];
        }
      }
      let pNext: ParsedSubReplyPage | null = await fetchReplyPage(targetPn);
      let nextPn: number = targetPn - 1;
      let skipProbes: number = 0;
      while (pNext !== null && pNext.items.length === 0 && nextPn >= 1 && skipProbes < 2) {
        pNext = await fetchReplyPage(nextPn);
        nextPn -= 1;
        skipProbes += 1;
      }
      if (pNext === null) {
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: false
        });
        return [];
      }
      const sortedNext: CommentItem[] = sortSubRepliesLocal(pNext.items, SUB_REPLY_SORT_TIME_DESC);
      BiliCommentApi.putSubReplyCursor(cursorKey, {
        sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: nextPn, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: nextPn >= 1, hasPrev: false, ok: true
      });
      return finalize(sortedNext, pNext.detectedUpMid);
    }

    // 3. 按时间最早（升序）与跟随默认（0）：直接按 pn=1..N 正序分页；显式升序模式额外执行稳定 ctime 升序校验
    const pAsc: ParsedSubReplyPage | null = await fetchReplyPage(page);
    if (pAsc === null) {
      BiliCommentApi.putSubReplyCursor(cursorKey, {
        sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: false, hasPrev: false, ok: false
      });
      return [];
    }
    const ordered: CommentItem[] = subSort === SUB_REPLY_SORT_TIME_ASC
      ? sortSubRepliesLocal(pAsc.items, SUB_REPLY_SORT_TIME_ASC)
      : pAsc.items;
    const ascHasMore: boolean = ordered.length > 0 && (pAsc.totalCount > 0 ? (page * pageSize < pAsc.totalCount) : ordered.length >= pageSize);
    BiliCommentApi.putSubReplyCursor(cursorKey, {
      sortMode: subSort, detailMode: false, detailApiMode: 0, detailNext: 0, detailPrev: 0, reverseNextPn: 0, grpcMode: false, grpcOffset: '', grpcPrevOffset: '', hasMore: ascHasMore, hasPrev: false, ok: true
    });
    return finalize(ordered, pAsc.detectedUpMid);
  }

  /**
   * 锚定楼中楼向上回拉更早回复（严格仅更新顶部 prev/prevOffset 游标，保持底部 next/hasMore 游标互不干扰）。
   */
  static async fetchPrevSubComments(
    oid: string,
    type: number,
    rootRpid: string,
    fallbackUpMid: number = 0,
    extraUpMids?: number[],
    sortOverride?: number
  ): Promise<CommentItem[]> {
    const effectiveOid: string = normalizeReplyOid(oid);
    if (effectiveOid === '' || effectiveOid === '0' || rootRpid.trim() === '') {
      return [];
    }
    const cfg = PrefsStore.settings();
    const subSort: number = resolveEffectiveSubReplySort(
      cfg.subReplySortMode, cfg.subReplyTimeAsc, sortOverride
    );
    const hasLogin: boolean = BiliHttp.hasLoginCookie();
    const cursorKey: string = String(type) + '_' + effectiveOid + '_' + rootRpid + '_' + String(subSort) + '_' +
      replyCursorChannelTag(hasLogin, cfg.guestFullComments);
    const prev: SubReplyCursorState | undefined = BiliCommentApi.subReplyCursorMap.get(cursorKey);
    if (prev === undefined || !prev.hasPrev) {
      return [];
    }

    const finalize = (rawItems: CommentItem[], detectedUpMid: number): CommentItem[] => {
      enrichCommentListReplyMentions(rawItems);
      const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(rawItems, detectedUpMid, true);
      AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
      return outcome.items;
    };

    if (prev.grpcMode && prev.grpcPrevOffset !== '') {
      const reqBytes: Uint8Array | null = encodeDetailListReq(
        effectiveOid, type, rootRpid, 2, prev.grpcPrevOffset, '', 0
      );
      const tr: GrpcTransportResult = await BiliCommentApi.postReplyGrpc(BILI_GRPC_REPLY_DETAIL_LIST, reqBytes);
      if (!tr.ok || tr.payload === null) {
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: prev.sortMode,
          detailMode: false,
          detailApiMode: 0,
          detailNext: 0,
          detailPrev: 0,
          reverseNextPn: 0,
          grpcMode: true,
          grpcOffset: prev.grpcOffset,
          grpcPrevOffset: '',
          hasMore: prev.hasMore,
          hasPrev: false,
          ok: false
        });
        return [];
      }
      const decoded: GrpcDetailListDecoded = decodeDetailListReply(tr.payload);
      const detectedUpMid: number = decoded.upMid > 0 ? decoded.upMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = BiliCommentApi.buildGrpcUpMidSet(
        decoded.upMidStr, decoded.upMid, fallbackUpMid, extraUpMids
      );
      const rawList: CommentItem[] = [];
      for (let i = 0; i < decoded.replies.length; i++) {
        const parsed: CommentItem | null = convertGrpcReplyObj(
          decoded.replies[i], effectiveOid, type, false, upMidSet, false
        );
        if (parsed !== null) {
          rawList.push(parsed);
        }
      }
      const nextPrevOff: string = (!decoded.isBegin && decoded.prevOffset !== '' &&
        decoded.prevOffset !== prev.grpcPrevOffset && rawList.length > 0)
        ? decoded.prevOffset : '';
      BiliCommentApi.putSubReplyCursor(cursorKey, {
        sortMode: prev.sortMode,
        detailMode: false,
        detailApiMode: 0,
        detailNext: 0,
        detailPrev: 0,
        reverseNextPn: 0,
        grpcMode: true,
        grpcOffset: prev.grpcOffset,
        grpcPrevOffset: nextPrevOff,
        hasMore: prev.hasMore,
        hasPrev: nextPrevOff !== '',
        ok: true
      });
      return finalize(rawList, detectedUpMid);
    }

    if (prev.detailMode && prev.detailPrev > 0) {
      await BiliHttp.ensureBuvid();
      const apiMode: number = prev.detailApiMode > 0 ? prev.detailApiMode : 2;
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v2/reply/detail',
        {
          'type': String(type),
          'oid': effectiveOid,
          'root': rootRpid,
          'mode': String(apiMode),
          'prev': String(prev.detailPrev),
          'ps': '20'
        }
      );
      if (!res.ok || res.raw === null) {
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: prev.sortMode,
          detailMode: true,
          detailApiMode: apiMode,
          detailNext: prev.detailNext,
          detailPrev: 0,
          reverseNextPn: 0,
          grpcMode: false,
          grpcOffset: '',
          grpcPrevOffset: '',
          hasMore: prev.hasMore,
          hasPrev: false,
          ok: false
        });
        return [];
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const rootObj: Record<string, Object> | null = data !== null ? asObj(data['root']) : null;
      if (data === null || rootObj === null) {
        BiliCommentApi.putSubReplyCursor(cursorKey, {
          sortMode: prev.sortMode,
          detailMode: true,
          detailApiMode: apiMode,
          detailNext: prev.detailNext,
          detailPrev: 0,
          reverseNextPn: 0,
          grpcMode: false,
          grpcOffset: '',
          grpcPrevOffset: '',
          hasMore: prev.hasMore,
          hasPrev: false,
          ok: true
        });
        return [];
      }
      const upperObj: Record<string, Object> | null = asObj(data['upper']);
      const apiUpMid: number = upperObj !== null ? asNum(upperObj['mid_str'] ?? upperObj['mid']) : 0;
      const detectedUpMid: number = apiUpMid > 0 ? apiUpMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
      const upMidSet: Set<string> = buildUpMidSet(upperObj, fallbackUpMid, extraUpMids);
      const rootMemberObj: Record<string, Object> | null = asObj(rootObj['member']);
      if (rootMemberObj !== null) {
        BiliCommentApi.rememberMentionMid(asStr(rootMemberObj['uname']), asNum(rootMemberObj['mid']));
      }
      const rawReplies = rootObj['replies'];
      const out: CommentItem[] = [];
      if (Array.isArray(rawReplies)) {
        for (let i = 0; i < rawReplies.length; i++) {
          const obj: Record<string, Object> | null = asObj(rawReplies[i] as Object);
          if (obj !== null) {
            const parsed: CommentItem | null = parseCommentObj(obj, effectiveOid, type, false, upMidSet);
            if (parsed !== null) {
              out.push(parsed);
            }
          }
        }
      }
      const cursorObj: Record<string, Object> | null = asObj(data['cursor']);
      const nextPrevVal: number = cursorObj !== null ? asNum(cursorObj['prev'], 0) : 0;
      const isBegin: boolean = cursorObj !== null ? (cursorObj['is_begin'] === true || nextPrevVal <= 0) : true;
      const stillHasPrev: boolean = !isBegin && nextPrevVal > 0 && nextPrevVal !== prev.detailPrev && out.length > 0;
      BiliCommentApi.putSubReplyCursor(cursorKey, {
        sortMode: prev.sortMode,
        detailMode: true,
        detailApiMode: apiMode,
        detailNext: prev.detailNext,
        detailPrev: stillHasPrev ? nextPrevVal : 0,
        reverseNextPn: 0,
        grpcMode: false,
        grpcOffset: '',
        grpcPrevOffset: '',
        hasMore: prev.hasMore,
        hasPrev: stillHasPrev,
        ok: true
      });
      return finalize(out, detectedUpMid);
    }

    return [];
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
      totalMaxFloor: 0,
      ok: false
    };
    const effectiveOid: string = normalizeReplyOid(oid);
    const cleanRoot: string = rootRpid.trim();
    const cleanDialog: string = dialogRpid.trim();
    if (effectiveOid === '' || effectiveOid === '0' || cleanRoot === '' || cleanDialog === '') {
      return emptyPage;
    }

    // 未登录且开启「未登录查看全部评论」时，优先走 gRPC DialogList 支持完整对话链分页
    if (shouldUseGuestReplyGrpc(BiliHttp.hasLoginCookie(), PrefsStore.settings().guestFullComments)) {
      const cleanOffset: string = paginationOffset.trim();
      const reqBytes: Uint8Array | null = encodeDialogListReq(
        effectiveOid, type, cleanRoot, cleanDialog, cleanOffset
      );
      const tr: GrpcTransportResult = await BiliCommentApi.postReplyGrpc(BILI_GRPC_REPLY_DIALOG_LIST, reqBytes);
      if (tr.ok && tr.payload !== null) {
        const decoded: GrpcDialogListDecoded = decodeDialogListReply(tr.payload);
        const detectedUpMid: number = decoded.upMid > 0 ? decoded.upMid : (fallbackUpMid > 0 ? fallbackUpMid : 0);
        const upMidSet: Set<string> = BiliCommentApi.buildGrpcUpMidSet(
          decoded.upMidStr, decoded.upMid, fallbackUpMid, extraUpMids
        );
        const out: CommentItem[] = [];
        for (let i = 0; i < decoded.replies.length; i++) {
          const parsed: CommentItem | null = convertGrpcReplyObj(
            decoded.replies[i], effectiveOid, type, false, upMidSet, false
          );
          if (parsed !== null) {
            out.push(parsed);
          }
        }
        const nextOff: string = decoded.nextOffset;
        const hasMore: boolean = !decoded.isEnd && out.length > 0 && nextOff !== '' && nextOff !== cleanOffset;
        enrichCommentListReplyMentions(out);
        const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(out, detectedUpMid, true);
        AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
        return {
          items: outcome.items,
          nextMinFloor: decoded.nextCursor,
          nextOffset: nextOff,
          hasMore: hasMore,
          totalMaxFloor: 0,
          ok: true
        };
      }
      if (cleanOffset !== '') {
        return emptyPage;
      }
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
    enrichCommentListReplyMentions(out);
    const outcome: CommentFilterOutcome = HomeFilterEngine.filterCommentsWithStats(out, detectedUpMid, true);
    AiCommentGuard.mergeScopeStats(effectiveOid, type, outcome.stats, false);
    return {
      items: outcome.items,
      nextMinFloor: nextMinFloor,
      nextOffset: nextOffset,
      hasMore: hasMore,
      totalMaxFloor: totalMaxFloor,
      ok: true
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
    const myMid: number = BiliCommentApi.currentUserMid();
    if (myMid <= 0) {
      return false;
    }
    return (c.mid > 0 && c.mid === myMid) || (ownerMid > 0 && ownerMid === myMid);
  }

  static async deleteComment(oid: string, type: number, rpid: string): Promise<boolean> {
    BiliCommentApi.lastCommentError = '';
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    const cleanRpid: string = rpid.trim();
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0' || cleanRpid === '') {
      BiliCommentApi.lastCommentError = csrf === '' ? '请先登录 B 站账号' : '评论参数无效';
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
        BiliCommentApi.lastCommentError = res.message !== '' ? res.message : '评论不存在或已被删除';
      } else {
        BiliCommentApi.lastCommentError = res.message !== '' ? res.message : '删除评论失败';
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
    pictures?: UploadedDynPic[],
    atNameToMid?: Record<string, number>
  ): Promise<boolean> {
    BiliCommentApi.lastCommentError = '';
    BiliCommentApi.lastPostedComment = null;
    const csrf: string = BiliHttp.csrfToken();
    const effectiveOid: string = normalizeReplyOid(oid);
    const clean: string = message.trim();
    const hasPics: boolean = pictures !== undefined && pictures.length > 0;
    if (csrf === '' || effectiveOid === '' || effectiveOid === '0' || (clean === '' && !hasPics)) {
      BiliCommentApi.lastCommentError = csrf === ''
        ? '请先登录 B 站账号'
        : ((effectiveOid === '' || effectiveOid === '0') ? '视频标识无效，请稍后重试' : '请输入评论内容或选择图片');
      return false;
    }
    const resolvedAtMap: Record<string, number> = clean.indexOf('@') >= 0
      ? await BiliCommentApi.resolvePostAtNameToMid(clean, atNameToMid)
      : {};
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
    if (Object.keys(resolvedAtMap).length > 0) {
      form['at_name_to_mid'] = JSON.stringify(resolvedAtMap);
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
      BiliCommentApi.lastCommentError = res.message !== '' ? res.message : '发表评论失败';
    } else if (res.raw !== null) {
      const dataObj: Record<string, Object> | null = asObj(res.raw['data']);
      const replyObj: Record<string, Object> | null = dataObj !== null ? asObj(dataObj['reply']) : null;
      if (replyObj !== null) {
        const parsedPosted: CommentItem | null = parseCommentObj(replyObj, effectiveOid, type, false, new Set<string>());
        if (parsedPosted !== null) {
          // 若服务端即刻回包省略了 members/at_name_to_mid，本地补齐已解析的 @ 提及与回复目标，确保发出瞬间即显蓝可点
          const fallbackMentions: Record<string, number> = {};
          const rKeys: string[] = Object.keys(resolvedAtMap);
          for (let i = 0; i < rKeys.length; i++) {
            fallbackMentions[rKeys[i]] = resolvedAtMap[rKeys[i]];
          }
          const replyPrefixMatch: RegExpMatchArray | null = parsedPosted.content.match(/^回复\s*@([^\s:：]+)\s*[:：]/);
          if (replyPrefixMatch !== null && replyPrefixMatch.length > 1) {
            const pName: string = normalizeMentionUname(replyPrefixMatch[1]);
            if (pName !== '' && fallbackMentions[pName] === undefined) {
              const pMid: number = BiliCommentApi.lookupCachedMentionMid(pName);
              if (pMid > 0) {
                fallbackMentions[pName] = pMid;
              }
            }
          }
          if (Object.keys(fallbackMentions).length > 0) {
            parsedPosted.jumpLinks = mergeMentionLinksIntoJumpLinks(
              parsedPosted.jumpLinks,
              fallbackMentions,
              parsedPosted.content
            );
          }
          BiliCommentApi.lastPostedComment = parsedPosted;
        }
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
}
