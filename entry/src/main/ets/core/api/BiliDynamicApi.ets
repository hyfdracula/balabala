import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AiContentLabel, ContentNoticeInfo } from '../../common/AiContentLabel';
import { ParsedBiliLink, parseBiliLink } from '../../common/BiliLinkParser';
import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import {
  hasCommercialUrlInText,
  isBiliHostOrShortlinkUrl,
  isCommercialUrl,
  isPlainHttpWebUrl
} from '../../common/CommentLinkHelper';
import { DiagLog } from '../../common/DiagLog';
import {
  buildLotteryJumpLink,
  extractDynamicIdFromJumpUrl,
  isLotteryRichNodeType
} from '../../common/DynamicLotteryJumpHelper';
import {
  buildViewPictureJumpLink,
  countNonOverlappingOccurrences,
  extractAllPicsFromDynamicItemRaw,
  isPlaceholderArticleUrl,
  isViewPictureNodeType,
  parseDetailPicApiResponse,
  shiftOccurrenceJumpLinksForPrefix
} from '../../common/DynamicRichPictureHelper';
import {
  DynamicUpdateParseResult,
  normalizeDynamicBaselineId,
  parseDynamicPortalUpdateFallback,
  parseDynamicUpdateApiResult
} from '../../common/DynamicUnreadPolicy';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { extractOfficialVerifyFromUserRaw } from '../../common/OfficialVerifyRules';
import {
  CommentJumpLink,
  DynamicFeedItem,
  DynamicLiveUpItem,
  DynamicQaJumpInfo,
  DynamicReserveInfo,
  DynamicUpItem,
  UploadedDynPic
} from '../../common/Types';
import { BILI_API_BASE, BILI_LIVE_BASE, BILI_VC_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import {
  detectRawDynamicIsLottery,
  isLotteryNoticeText,
  isLotteryUrl
} from '../filter/DynamicLotteryRules';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';
import { BiliEmoteApi } from './BiliEmoteApi';
import { asNum, asObj, asStr } from './BiliApiJson';
import { BiliVideoActionApi, VideoActionResult } from './BiliVideoActionApi';
import {
  shouldSkipDynamicFeedFallbackOnError,
  shouldSkipDynamicFeedFallbackOnTransportError,
  shouldSkipWbiSpaceFallbackOnRiskControl
} from '../../feature/dynamic/DynamicSwipePolicy';
import {
  normalizeDynamicBodyText,
  rememberDynamicImageRatio
} from '../../feature/dynamic/DynamicDetailLayoutRules';

const DYN_FEED_FEATURES: string =
  'itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote,decorationCard,onlyfansAssetsV2,' +
  'forwardListHidden,ugcDelete,onlyfansQaCard,commentsNewVersion,avatarAutoTheme,' +
  'sunflowerStyle,cardsEnhance,eva3CardOpus,eva3CardVideo,eva3CardComment,eva3CardVote,eva3CardUser';

export interface DynamicFeedPage {
  items: DynamicFeedItem[];
  offset: string;
  hasMore: boolean;
  error: string;
  pageNum?: number;
  rawCount?: number;
  filteredAll?: boolean;
  updateBaseline?: string;
}

export interface DynamicReserveClickResult {
  ok: boolean;
  finalBtnStatus: number;
  reserveUpdate: number;
  descUpdate: string;
  toast: string;
  message: string;
}

export interface DynamicThumbTarget {
  dynId: string;
  dynType?: string;
  videoBvid?: string;
  videoAid?: number;
  isForward?: boolean;
}

export interface DynamicThumbResult {
  ok: boolean;
  code: number;
  message: string;
  liked: boolean;
  alreadySynced?: boolean;
  route?: 'archive' | 'dyn_web' | 'dyn_vc';
}

export function buildDynamicThumbTarget(item: DynamicFeedItem): DynamicThumbTarget {
  return {
    dynId: item.id,
    dynType: item.type,
    videoBvid: item.videoBvid,
    videoAid: item.videoAid,
    isForward: item.type === 'DYNAMIC_TYPE_FORWARD' || item.origItem !== undefined
  };
}

/**
 * 判定该动态点赞是否应直走视频稿件点赞链路（/x/web-interface/archive/like + App 端兜底）：
 * - B 站视频投稿/动态视频（DYNAMIC_TYPE_AV）的 module_stat.like 与稿件点赞共用同一底层实体；
 * - 实测对「发布了动态视频 / 充电专属视频」调用 /x/dynamic/feed/dyn/thumb 会返回 code=0 但服务端静默丢弃不落库，
 *   直走稿件点赞接口可 100% 持久生效并同步动态流与播放页，同时复用 65006/65004 幂等自愈与 App 端风控兜底；
 * - 转发动态（DYNAMIC_TYPE_FORWARD）与合集更新（DYNAMIC_TYPE_UGC_SEASON）仍走动态本体点赞，避免误赞原视频。
 */
export function shouldUseArchiveLikeForDynamic(target: DynamicThumbTarget): boolean {
  if (target.isForward === true) {
    return false;
  }
  const cleanType: string = (target.dynType ?? '').trim();
  if (cleanType === 'DYNAMIC_TYPE_FORWARD' || cleanType === 'DYNAMIC_TYPE_UGC_SEASON') {
    return false;
  }
  const hasBv: boolean = (target.videoBvid ?? '').trim() !== '';
  const hasAid: boolean = target.videoAid !== undefined && Number.isFinite(target.videoAid) && target.videoAid > 0;
  if (!hasBv && !hasAid) {
    return false;
  }
  return cleanType === 'DYNAMIC_TYPE_AV' || cleanType === '';
}

export function mapDynamicThumbErrorMessage(res: HttpJsonResult | null): string {
  if (res === null) {
    return '点赞操作失败，请稍后重试';
  }
  if (res.code === -101) {
    return '登录状态已过期，请重新登录';
  }
  if (res.code === -111) {
    return '登录校验失效，请重新登录';
  }
  if (res.code === -352 || res.code === -412 || res.statusCode === 412) {
    return '点赞触发风控校验，请稍后重试';
  }
  if (res.code === -509) {
    return '操作太频繁，请稍后再试';
  }
  if (res.code === 4100001 || res.code === -400) {
    return '动态参数异常，请刷新后重试';
  }
  if (res.code === 4101131 || res.code === 4101135) {
    return '该动态不存在或已删除';
  }
  if (res.statusCode === 0) {
    return '网络异常，请检查网络后重试';
  }
  return res.message !== '' ? res.message : '点赞操作失败，请稍后重试';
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

export interface FilteredDynamicPageStep {
  items: DynamicFeedItem[];
  rawCount: number;
  offset: string;
  hasMore: boolean;
  error: string;
  noData: boolean;
  updateBaseline?: string;
}

export interface CollectedDynamicPagesResult {
  items: DynamicFeedItem[];
  rawCount: number;
  offset: string;
  hasMore: boolean;
  pageNum: number;
  error: string;
  noData: boolean;
  filteredAll: boolean;
  attempts: number;
  updateBaseline?: string;
}

/**
 * 动态流受控补页游标推进器（纯逻辑，支持 Node 单测）：
 * - 服务端有数据但整页被本地规则（如隐藏直播通知/视频投稿/带货等）过滤完时，严格沿服务端 offset 最多补拉 maxAttempts 页；
 * - 遇到报错、产出可见动态、服务端无更多数据、offset 为空或停滞时立刻终止，杜绝死循环与页码漂移。
 */
export async function collectFilteredDynamicPages(
  initialOffset: string,
  initialPageNum: number,
  maxAttempts: number,
  fetchPage: (offset: string, pageNum: number) => Promise<FilteredDynamicPageStep>
): Promise<CollectedDynamicPagesResult> {
  let curOffset: string = initialOffset;
  let curPage: number = Math.max(1, initialPageNum);
  let lastFetchedPage: number = curPage;
  const safeMax: number = Math.max(1, maxAttempts);
  let totalRawCount: number = 0;
  let attempts: number = 0;
  let firstUpdateBaseline: string = '';
  let lastPage: FilteredDynamicPageStep = {
    items: [],
    rawCount: 0,
    offset: initialOffset,
    hasMore: false,
    error: '',
    noData: false
  };

  for (let attempt = 0; attempt < safeMax; attempt++) {
    attempts += 1;
    lastFetchedPage = curPage;
    lastPage = await fetchPage(curOffset, curPage);
    if (firstUpdateBaseline === '' && lastPage.updateBaseline !== undefined && lastPage.updateBaseline !== '') {
      firstUpdateBaseline = lastPage.updateBaseline;
    }
    totalRawCount += lastPage.rawCount;
    if (lastPage.error !== '' || lastPage.items.length > 0 || lastPage.rawCount === 0) {
      break;
    }
    if (!lastPage.hasMore || lastPage.offset === '' || lastPage.offset === curOffset) {
      break;
    }
    if (attempt + 1 < safeMax) {
      curOffset = lastPage.offset;
      curPage += 1;
    }
  }

  const filteredAll: boolean = lastPage.error === '' && lastPage.items.length === 0 && totalRawCount > 0;
  return {
    items: lastPage.error !== '' ? [] : lastPage.items,
    rawCount: totalRawCount,
    offset: lastPage.offset,
    hasMore: lastPage.hasMore,
    pageNum: lastFetchedPage,
    error: lastPage.error,
    noData: lastPage.noData,
    filteredAll: filteredAll,
    attempts: attempts,
    updateBaseline: firstUpdateBaseline !== '' ? firstUpdateBaseline : undefined
  };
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
      fetchedAt: Date.now(),
      isLottery: (desc3 !== '' ||
        asNum(resObj['lottery_type'], 0) > 0 ||
        isLotteryUrl(desc3JumpUrl) ||
        isLotteryUrl(jumpUrl) ||
        isLotteryUrl(btnJumpUrl)) ? true : undefined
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
      fetchedAt: Date.now(),
      isLottery: true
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

/** 扫描动态富文本节点是否包含商品卡片节点或商业推广跳转链接（覆盖无 additional 卡片的图文带货） */
export function hasRichTextGoodsNode(rawNodes: Object | undefined): boolean {
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return false;
  }
  for (let i = 0; i < rawNodes.length; i++) {
    const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
    if (node === null) {
      continue;
    }
    const nodeType: string = asStr(node['type']).trim().toUpperCase();
    if (nodeType === 'RICH_TEXT_NODE_TYPE_GOODS' || asObj(node['goods']) !== null) {
      return true;
    }
    const rawJump: string = normalizeDynJumpUrl(asStr(node['jump_url']));
    if (rawJump !== '' && isCommercialUrl(rawJump)) {
      return true;
    }
  }
  return false;
}

/** 统一判定动态 `module_dynamic` 原始结构是否携带官方商品/商业带货特征 */
export function detectRawDynamicIsGoods(
  dynObj: Record<string, Object> | null,
  fallbackText: string = ''
): boolean {
  if (fallbackText !== '' && hasCommercialUrlInText(fallbackText)) {
    return true;
  }
  if (dynObj === null) {
    return false;
  }
  const additional: Record<string, Object> | null = asObj(dynObj['additional']);
  if (additional !== null) {
    const addType: string = asStr(additional['type']);
    // B 站接口对未命中的 union 字段会显式返回 null，不能用 !== undefined 误判
    if (addType === 'ADDITIONAL_TYPE_GOODS' || asObj(additional['goods']) !== null) {
      return true;
    }
    const addCommon: Record<string, Object> | null = asObj(additional['common']);
    if (addCommon !== null && isCommercialUrl(normalizeDynJumpUrl(asStr(addCommon['jump_url'])))) {
      return true;
    }
  }
  const desc: Record<string, Object> | null = asObj(dynObj['desc']);
  if (desc !== null && hasRichTextGoodsNode(desc['rich_text_nodes'])) {
    return true;
  }
  const major: Record<string, Object> | null = asObj(dynObj['major']);
  if (major !== null) {
    const opus: Record<string, Object> | null = asObj(major['opus']);
    const summary: Record<string, Object> | null = opus !== null ? asObj(opus['summary']) : null;
    if (summary !== null && hasRichTextGoodsNode(summary['rich_text_nodes'])) {
      return true;
    }
    const commonObj: Record<string, Object> | null = asObj(major['common']);
    if (commonObj !== null && isCommercialUrl(normalizeDynJumpUrl(asStr(commonObj['jump_url'])))) {
      return true;
    }
  }
  return false;
}

function resolveRawDynamicId(raw: Record<string, Object> | null): string {
  if (raw === null) {
    return '';
  }
  const idStr: string = asStr(raw['id_str']).trim();
  if (idStr !== '' && idStr !== '0') {
    return idStr;
  }
  const idVal: string = asStr(raw['id']).trim();
  if (idVal !== '' && idVal !== '0') {
    return idVal;
  }
  const basic: Record<string, Object> | null = asObj(raw['basic']);
  if (basic !== null) {
    const fromBasic: string = extractDynamicIdFromJumpUrl(asStr(basic['jump_url']));
    if (fromBasic !== '') {
      return fromBasic;
    }
  }
  const modules: Record<string, Object> | null = asObj(raw['modules']);
  const dyn: Record<string, Object> | null = modules !== null ? asObj(modules['module_dynamic']) : null;
  const major: Record<string, Object> | null = dyn !== null ? asObj(dyn['major']) : null;
  const opus: Record<string, Object> | null = major !== null ? asObj(major['opus']) : null;
  if (opus !== null) {
    const fromOpus: string = extractDynamicIdFromJumpUrl(asStr(opus['jump_url']));
    if (fromOpus !== '') {
      return fromOpus;
    }
  }
  return idStr !== '' ? idStr : idVal;
}

function extractRichTextJumpLinks(
  rawNodes: Object | undefined,
  out: CommentJumpLink[],
  fallbackDynId: string = '',
  lotteryBusinessId: string = ''
): void {
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return;
  }
  let scanPrior: string = '';
  for (let i = 0; i < rawNodes.length; i++) {
    const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
    if (node === null) {
      continue;
    }
    const nodeType: string = asStr(node['type']).trim().toUpperCase();
    const rawOrigText: string = asStr(node['orig_text']);
    const rawNodeText: string = asStr(node['text']);
    const nodeTextPiece: string = rawOrigText !== '' ? rawOrigText : rawNodeText;

    if (nodeType === 'RICH_TEXT_NODE_TYPE_EMOJI' || asObj(node['emoji']) !== null) {
      scanPrior += '\u0000';
      continue;
    }
    if (nodeType === 'RICH_TEXT_NODE_TYPE_GOODS' || asObj(node['goods']) !== null) {
      scanPrior += nodeTextPiece;
      continue;
    }
    if (isViewPictureNodeType(nodeType)) {
      const vpKey: string = rawOrigText.trim() !== ''
        ? rawOrigText.trim()
        : (rawNodeText.trim() !== '' ? rawNodeText.trim() : '查看图片');
      const occ: number = countNonOverlappingOccurrences(scanPrior, vpKey);
      const vpLink: CommentJumpLink | null = buildViewPictureJumpLink(node, fallbackDynId, occ);
      if (vpLink !== null) {
        out.push(vpLink);
      }
      scanPrior += nodeTextPiece !== '' ? nodeTextPiece : vpKey;
      continue;
    }
    if (isLotteryRichNodeType(nodeType, node)) {
      const lotKey: string = rawOrigText.trim() !== ''
        ? rawOrigText.trim()
        : (rawNodeText.trim() !== '' ? rawNodeText.trim() : '互动抽奖');
      const occ: number = countNonOverlappingOccurrences(scanPrior, lotKey);
      const targetBizId: string = lotteryBusinessId !== '' ? lotteryBusinessId : fallbackDynId;
      const lotLink: CommentJumpLink | null = buildLotteryJumpLink(node, targetBizId, occ);
      if (lotLink !== null) {
        out.push(lotLink);
      }
      scanPrior += nodeTextPiece !== '' ? nodeTextPiece : lotKey;
      continue;
    }

    let rawJump: string = normalizeDynJumpUrl(asStr(node['jump_url']));
    if ((rawJump === '' || isPlaceholderArticleUrl(rawJump)) && nodeType === 'RICH_TEXT_NODE_TYPE_CV') {
      const cvRid: string = asStr(node['rid']).trim();
      if (/^\d+$/.test(cvRid) && Number(cvRid) > 0) {
        rawJump = 'https://www.bilibili.com/read/cv' + cvRid;
      }
    }
    if (rawJump === '' || isCommercialUrl(rawJump)) {
      scanPrior += nodeTextPiece;
      continue;
    }
    const origText: string = rawOrigText.trim();
    const nodeText: string = rawNodeText.trim();
    const key: string = origText !== '' ? origText : nodeText;
    if (key === '') {
      scanPrior += nodeTextPiece;
      continue;
    }
    const allowBiliParse: boolean = !isPlainHttpWebUrl(rawJump) || isBiliHostOrShortlinkUrl(rawJump);
    const parsed: ParsedBiliLink | null = allowBiliParse ? parseBiliLink(rawJump) : null;
    let dup: boolean = false;
    for (let j = 0; j < out.length; j++) {
      if (out[j].key === key && out[j].kind !== 'view_picture' && out[j].kind !== 'lottery') {
        dup = true;
        break;
      }
    }
    if (dup) {
      scanPrior += nodeTextPiece;
      continue;
    }
    if (parsed === null) {
      if ((nodeType === 'RICH_TEXT_NODE_TYPE_WEB' || isPlainHttpWebUrl(key)) &&
        rawJump.toLowerCase().indexOf('search.bilibili.com') < 0 &&
        isPlainHttpWebUrl(rawJump)) {
        const webTitle: string = isPlainHttpWebUrl(key)
          ? key
          : ((nodeText !== '' && nodeText !== '网页链接') ? nodeText : key);
        out.push({
          key: key,
          title: webTitle,
          url: rawJump,
          kind: 'web'
        });
      }
      scanPrior += nodeTextPiece;
      continue;
    }
    const isGenericLabel: boolean = nodeText === '' || nodeText === '网页链接' || /^https?:\/\//i.test(nodeText);
    let title: string = nodeText !== '' ? nodeText : key;
    if (parsed.kind === 'lottery' && isGenericLabel) {
      title = '互动抽奖';
    } else if (parsed.kind === 'upower_qa' && isGenericLabel) {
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
    scanPrior += nodeTextPiece;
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

export function parseDynamicItem(raw: Record<string, Object>, depth: number = 0): DynamicFeedItem | null {
  const id: string = resolveRawDynamicId(raw);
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
  const origRawForLottery: Record<string, Object> | null = depth < 1 ? asObj(raw['orig']) : null;
  const origIdHint: string = origRawForLottery !== null ? resolveRawDynamicId(origRawForLottery) : '';
  const lotteryBusinessId: string = (rawType === 'DYNAMIC_TYPE_FORWARD' && origIdHint !== '' && origIdHint !== '0')
    ? origIdHint
    : id;
  const authorType: string = author !== null ? asStr(author['type']) : '';
  const authorJumpUrl: string = author !== null ? asStr(author['jump_url']) : '';
  const basicJumpUrl: string = basic !== null ? asStr(basic['jump_url']) : '';
  const authorMidRaw: number = author !== null ? asNum(author['mid']) : 0;
  const authorNameVal: string = author !== null ? asStr(author['name']) : '';
  // 合集头像可来自横向封面，仅头像请求方形裁剪，剧集封面保留原比例。
  const authorFaceVal: string = author !== null ? Format.avatarUrl(asStr(author['face']), 120) : '';
  const isPgcDynType: boolean = rawType === 'DYNAMIC_TYPE_PGC' || rawType === 'DYNAMIC_TYPE_PGC_UNION';
  const isAuthorSpaceUrl: boolean = authorJumpUrl.indexOf('space.bilibili.com') >= 0;
  const isPgcAuthor: boolean = authorType === 'AUTHOR_TYPE_PGC' ||
    (isPgcDynType && authorType !== 'AUTHOR_TYPE_NORMAL' && !isAuthorSpaceUrl);
  const authorMidVal: number = isPgcAuthor ? 0 : authorMidRaw;
  const authorOfficialVerifyVal: number = !isPgcAuthor ? extractOfficialVerifyFromUserRaw(author).type : -1;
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
    let hasDescRichNodes: boolean = false;
    if (desc !== null) {
      text = asStr(desc['text']);
      const descNodes = desc['rich_text_nodes'];
      hasDescRichNodes = Array.isArray(descNodes) && (descNodes as Object[]).length > 0;
      BiliEmoteApi.registerFromRichNodes(descNodes);
      extractRichTextJumpLinks(descNodes, jumpLinks, id, lotteryBusinessId);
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
                rememberDynamicImageRatio(src, asNum(p['width'], 0), asNum(p['height'], 0));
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
          if (text === '') {
            text = asStr(summary['text']);
            extractRichTextJumpLinks(summary['rich_text_nodes'], jumpLinks, id, lotteryBusinessId);
          } else if (!hasDescRichNodes) {
            extractRichTextJumpLinks(summary['rich_text_nodes'], jumpLinks, id, lotteryBusinessId);
          }
        }
        const opusTitle: string = normalizeDynamicBodyText(asStr(opus['title']));
        if (opusTitle !== '') {
          const cleanBody: string = normalizeDynamicBodyText(text);
          if (cleanBody !== '') {
            shiftOccurrenceJumpLinksForPrefix(jumpLinks, opusTitle + '\n');
            text = opusTitle + '\n' + cleanBody;
          } else {
            text = opusTitle;
          }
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
                rememberDynamicImageRatio(src, asNum(p['width'], 0), asNum(p['height'], 0));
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

  let isGoods: boolean = detectRawDynamicIsGoods(dyn, text);
  let isChargeOnly: boolean = false;
  let isLottery: boolean = detectRawDynamicIsLottery(rawType, modules, basic);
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
      if (parsedOrig.isLottery === true) {
        isLottery = true;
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
    if (pgcCover === '' && author !== null) {
      pgcCover = Format.imgUrl(asStr(author['face']), 720);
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

  text = normalizeDynamicBodyText(text);

  return {
    id: id,
    type: rawType,
    authorMid: authorMidVal,
    authorName: authorNameVal,
    authorFace: authorFaceVal,
    authorOfficialVerify: authorOfficialVerifyVal >= 0 ? authorOfficialVerifyVal : undefined,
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
    isLottery: isLottery ? true : undefined,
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

export class BiliDynamicApi {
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
        face: Format.avatarUrl(asStr(obj['face']), 120),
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
            face: Format.avatarUrl(asStr(obj['face']), 120),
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
      const meta: DynamicUpListMoreResult = BiliDynamicApi.appendPortalUps(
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
        const meta2: DynamicUpListMoreResult = BiliDynamicApi.appendPortalUps(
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
        const metaU: DynamicUpListMoreResult = BiliDynamicApi.appendPortalUps(uRes.raw['data'], liveByMid, ups);
        upHasMore = metaU.hasMore;
        upOffset = metaU.offset;
      }
    }

    // 兜底 3：若动态门户均未返回关注 UP，自动按常访问顺序拉取用户关注列表，确保顶部 UP 栏永远可用
    if (ups.length === 0 && BiliHttp.hasLoginCookie()) {
      const selfMid: number = await BiliDynamicApi.resolveSelfMidForUpList();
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
          BiliDynamicApi.appendPortalUps(folRes.raw['data'], liveByMid, ups);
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
              face: Format.avatarUrl(asStr(obj['face']), 120),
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
      const authTag: string = BiliHttp.authIdentityTag();
      const mids: number[] = [];
      for (let i = 0; i < ups.length; i++) {
        mids.push(ups[i].mid);
      }
      FollowedUpLabel.rememberFollowedMids(authTag, mids, false);
      PrefsStore.saveFollowedMids(mids, authTag);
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
    const meta: DynamicUpListMoreResult = BiliDynamicApi.appendPortalUps(uRes.raw['data'], liveByMid, collected);
    if (collected.length > 0) {
      const authTag: string = BiliHttp.authIdentityTag();
      const mids: number[] = [];
      for (let i = 0; i < collected.length; i++) {
        mids.push(collected[i].mid);
      }
      FollowedUpLabel.rememberFollowedMids(authTag, mids, false);
      PrefsStore.saveFollowedMids(mids, authTag);
    }
    return { ups: collected, hasMore: meta.hasMore, offset: meta.offset };
  }

  static async fetchDynamicUpList(): Promise<DynamicUpItem[]> {
    const portal: DynamicPortalResult = await BiliDynamicApi.fetchDynamicPortal();
    return portal.ups;
  }

  private static async fetchDynamicFeedSinglePage(
    hostMid: number,
    type: string,
    offset: string,
    pageNum: number,
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<FilteredDynamicPageStep> {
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
    if (!res.ok && (
      shouldSkipDynamicFeedFallbackOnError(res.code, res.statusCode) ||
      shouldSkipDynamicFeedFallbackOnTransportError(res.ok, res.code, res.statusCode)
    )) {
      const isTransportErr: boolean = shouldSkipDynamicFeedFallbackOnTransportError(res.ok, res.code, res.statusCode);
      DiagLog.record(
        'DYN',
        'feed/all fast_abort type=' + resolvedType + ' http=' + String(res.statusCode) + ' code=' + String(res.code)
      );
      return {
        items: [],
        rawCount: 0,
        offset: '',
        hasMore: false,
        error: res.message !== '' ? res.message : (isTransportErr ? '网络连接异常，请稍后重试' : '请求过于频繁，请稍后重试'),
        noData: false
      };
    }
    if ((!res.ok || res.raw === null) && hostMid > 0 && res.code !== 4101132) {
      const fb: DynamicFeedPage = await BiliDynamicApi.fetchUpDynamics(
        hostMid,
        offset,
        fallbackAuthorName,
        fallbackAuthorFace,
        shouldSkipWbiSpaceFallbackOnRiskControl(res.code, res.statusCode)
      );
      return {
        items: fb.items,
        rawCount: fb.rawCount !== undefined ? fb.rawCount : fb.items.length,
        offset: fb.offset,
        hasMore: fb.hasMore,
        error: fb.error,
        noData: false
      };
    }

    // 失败或首页遭遇静默空包（非 4101132 无数据）时，依次降级为精简参数（对齐 PiliPlus）与 WBI 签名重试
    const cleanEmptyHostResp: boolean = hostMid > 0 && res.ok && res.raw !== null && res.code === 0 && !hasRawDynamicItems(res);
    const shouldRetry: boolean = !res.ok || res.raw === null ||
      (offset === '' && !hasRawDynamicItems(res) && res.code !== 4101132);
    if (shouldRetry && res.code !== 4101132) {
      if (!cleanEmptyHostResp) {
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
        } else if (!minRes.ok && (
          shouldSkipDynamicFeedFallbackOnError(minRes.code, minRes.statusCode) ||
          shouldSkipDynamicFeedFallbackOnTransportError(minRes.ok, minRes.code, minRes.statusCode)
        )) {
          res = minRes;
        }
        const minAborted: boolean = !minRes.ok && (
          shouldSkipDynamicFeedFallbackOnError(minRes.code, minRes.statusCode) ||
          shouldSkipDynamicFeedFallbackOnTransportError(minRes.ok, minRes.code, minRes.statusCode)
        );
        if (!hasRawDynamicItems(res) && res.code !== 4101132 && !minAborted) {
          const wbiRes: HttpJsonResult = await BiliHttp.getWbiJson(
            BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all',
            params,
            dynHeaders
          );
          if (hasRawDynamicItems(wbiRes) || (!res.ok && wbiRes.ok) || wbiRes.code === 4101132) {
            res = wbiRes;
          } else if (!wbiRes.ok && (
            shouldSkipDynamicFeedFallbackOnError(wbiRes.code, wbiRes.statusCode) ||
            shouldSkipDynamicFeedFallbackOnTransportError(wbiRes.ok, wbiRes.code, wbiRes.statusCode)
          )) {
            res = wbiRes;
          }
        }
      }
      if ((!res.ok || res.raw === null || !hasRawDynamicItems(res)) && hostMid > 0 && res.code !== 4101132 &&
        !shouldSkipDynamicFeedFallbackOnError(res.code, res.statusCode) &&
        !shouldSkipDynamicFeedFallbackOnTransportError(res.ok, res.code, res.statusCode)) {
        const fb: DynamicFeedPage = await BiliDynamicApi.fetchUpDynamics(
          hostMid,
          offset,
          fallbackAuthorName,
          fallbackAuthorFace,
          shouldSkipWbiSpaceFallbackOnRiskControl(res.code, res.statusCode)
        );
        if (fb.items.length > 0 || (fb.rawCount ?? 0) > 0 || !res.ok) {
          return {
            items: fb.items,
            rawCount: fb.rawCount !== undefined ? fb.rawCount : fb.items.length,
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
    const rawBaseline: string = normalizeDynamicBaselineId(asStr(data['update_baseline']));
    const topRawId: string = out.length > 0 ? normalizeDynamicBaselineId(out[0].id) : '';
    const resolvedBaseline: string = rawBaseline !== '' ? rawBaseline : topRawId;
    return {
      items: HomeFilterEngine.filterDynamics(out, hostMid > 0),
      rawCount: out.length,
      offset: asStr(data['offset']),
      hasMore: data['has_more'] === true,
      error: '',
      noData: out.length === 0,
      updateBaseline: resolvedBaseline !== '' ? resolvedBaseline : undefined
    };
  }

  /**
   * 轻量查询关注动态新增条数（不修改服务端已读态、不拉取完整卡片列表）：
   * - 已有本地已读基线时优先调用 `/x/polymer/web-dynamic/v1/feed/all/update`（精准统计基线之后的新动态数）；
   * - 首次开启无本地基线或主接口降级时走 `/x/web-interface/dynamic/entrance`，并在空基线零计数时用只读 `portal` 有更新 UP 数作一次性引导提示。
   */
  static async fetchDynamicUpdateCount(savedBaseline: string): Promise<DynamicUpdateParseResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: 'entrance' };
    }
    await BiliHttp.ensureBuvid();
    const normBase: string = normalizeDynamicBaselineId(savedBaseline);

    if (normBase !== '') {
      const updateParams: Record<string, string> = {
        'type': 'all',
        'update_baseline': normBase,
        'web_location': '333.1365'
      };
      const updateHeaders: Record<string, string> = {
        'referer': 'https://t.bilibili.com/',
        'origin': 'https://t.bilibili.com'
      };
      let res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all/update',
        updateParams,
        updateHeaders
      );
      if (!res.ok || res.raw === null) {
        res = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/feed/all/update',
          updateParams,
          updateHeaders
        );
      }
      if (res.ok && res.raw !== null) {
        const parsed: DynamicUpdateParseResult = parseDynamicUpdateApiResult(res.raw, normBase, 'feed_all_update');
        hilog.info(
          0x0000,
          'BalaBala',
          'dynUnread feed/all/update http=%{public}d code=%{public}d ok=%{public}d count=%{public}d',
          res.statusCode,
          res.code,
          parsed.ok ? 1 : 0,
          parsed.count
        );
        if (parsed.ok) {
          DiagLog.record(
            'DYN',
            'unread feed/all/update ok count=' + String(parsed.count) + ' baseLen=' + String(normBase.length)
          );
          return parsed;
        }
      } else {
        hilog.warn(
          0x0000,
          'BalaBala',
          'dynUnread feed/all/update fail http=%{public}d code=%{public}d',
          res.statusCode,
          res.code
        );
      }
    }

    const entranceParams: Record<string, string> = normBase !== ''
      ? {
        'alltype_offset': normBase,
        'video_offset': normBase,
        'article_offset': '0',
        'web_location': '333.1007'
      }
      : {
        'web_location': '333.1007'
      };
    const entranceHeaders: Record<string, string> = {
      'referer': 'https://www.bilibili.com/',
      'origin': 'https://www.bilibili.com'
    };
    let eRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/dynamic/entrance',
      entranceParams,
      entranceHeaders
    );
    if (!eRes.ok || eRes.raw === null) {
      eRes = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/web-interface/dynamic/entrance',
        entranceParams,
        entranceHeaders
      );
    }
    if (eRes.ok && eRes.raw !== null) {
      const parsed: DynamicUpdateParseResult = parseDynamicUpdateApiResult(eRes.raw, normBase, 'entrance');
      const dObj: Record<string, Object> | null = asObj(eRes.raw['data']);
      const uInfo: Record<string, Object> | null = dObj !== null ? asObj(dObj['update_info']) : null;
      const uType: string = uInfo !== null ? asStr(uInfo['type']) : '';
      const dKeys: string = dObj !== null ? Object.keys(dObj).join(',') : 'null';
      hilog.info(
        0x0000,
        'BalaBala',
        'dynUnread entrance http=%{public}d code=%{public}d count=%{public}d dot=%{public}d infoType=%{public}s base=%{public}d keys=%{public}s',
        eRes.statusCode,
        eRes.code,
        parsed.count,
        parsed.hasRedDot ? 1 : 0,
        uType,
        parsed.latestBaseline !== '' ? 1 : 0,
        dKeys
      );
      if (parsed.ok && (parsed.count > 0 || parsed.hasRedDot || normBase !== '')) {
        DiagLog.record(
          'DYN',
          'unread entrance ok count=' + String(parsed.count) + ' dot=' + String(parsed.hasRedDot)
        );
        return parsed;
      }
    }

    // 首次开启尚无本地已读基线且 entrance 未返回未读数时，只读探测 portal 有更新的关注 UP 数作为引导提示
    if (normBase === '') {
      const portalParams: Record<string, string> = { 'web_location': '333.1365' };
      const portalHeaders: Record<string, string> = {
        'referer': 'https://t.bilibili.com/',
        'origin': 'https://t.bilibili.com'
      };
      let pRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
        portalParams,
        portalHeaders
      );
      if (!pRes.ok || pRes.raw === null) {
        pRes = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/portal',
          portalParams,
          portalHeaders
        );
      }
      if (pRes.ok && pRes.raw !== null) {
        const portalParsed: DynamicUpdateParseResult = parseDynamicPortalUpdateFallback(pRes.raw);
        hilog.info(
          0x0000,
          'BalaBala',
          'dynUnread portal_bootstrap http=%{public}d code=%{public}d count=%{public}d',
          pRes.statusCode,
          pRes.code,
          portalParsed.count
        );
        if (portalParsed.ok) {
          DiagLog.record('DYN', 'unread portal bootstrap count=' + String(portalParsed.count));
          return portalParsed;
        }
      }
    }

    if (eRes.ok && eRes.raw !== null) {
      return parseDynamicUpdateApiResult(eRes.raw, normBase, 'entrance');
    }
    hilog.warn(
      0x0000,
      'BalaBala',
      'dynUnread entrance fail http=%{public}d code=%{public}d',
      eRes.statusCode,
      eRes.code
    );
    DiagLog.record(
      'DYN',
      'unread fetch fail http=' + String(eRes.statusCode) + ' code=' + String(eRes.code)
    );
    return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: 'entrance' };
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
    // 若服务端返回了动态但整页被本地屏蔽规则过滤完，自动向后补拉最多 2 页（对齐 PiliPlus loadNext）
    const collected: CollectedDynamicPagesResult = await collectFilteredDynamicPages(
      offset,
      pageNum,
      3,
      async (reqOffset: string, reqPage: number): Promise<FilteredDynamicPageStep> => {
        return await BiliDynamicApi.fetchDynamicFeedSinglePage(
          hostMid,
          type,
          reqOffset,
          reqPage,
          fallbackAuthorName,
          fallbackAuthorFace
        );
      }
    );

    if (collected.error !== '') {
      return {
        items: [],
        offset: collected.offset,
        hasMore: collected.hasMore,
        pageNum: collected.pageNum,
        rawCount: collected.rawCount,
        filteredAll: false,
        error: collected.error
      };
    }
    if (collected.filteredAll) {
      DiagLog.record('DYN', 'feed filtered all raw=' + String(collected.rawCount) + ' type=' + type);
      return {
        items: [],
        offset: collected.offset,
        hasMore: collected.hasMore,
        pageNum: collected.pageNum,
        rawCount: collected.rawCount,
        filteredAll: true,
        updateBaseline: collected.updateBaseline,
        error: '当前动态已被过滤规则隐藏，可在设置 → 动态与评论过滤中调整'
      };
    }
    if (collected.items.length === 0 && offset === '' && collected.rawCount === 0 && !collected.noData) {
      DiagLog.record('DYN', 'feed empty type=' + type + ' host=' + String(hostMid > 0));
    }
    return {
      items: collected.items,
      offset: collected.offset,
      hasMore: collected.hasMore,
      pageNum: collected.pageNum,
      rawCount: collected.rawCount,
      filteredAll: false,
      updateBaseline: collected.updateBaseline,
      error: ''
    };
  }

  private static async fetchUpSpaceFeedSinglePage(
    hostMid: number,
    offset: string
  ): Promise<FilteredDynamicPageStep> {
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
    if (!res.ok || res.raw === null) {
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '', noData: true };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawItems = data !== null ? data['items'] : undefined;
    if (data === null || !Array.isArray(rawItems) || rawItems.length === 0) {
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '', noData: true };
    }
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
      rawCount: out.length,
      offset: asStr(data['offset']),
      hasMore: data['has_more'] === true,
      error: '',
      noData: out.length === 0
    };
  }

  private static async fetchUpOpusSinglePage(
    hostMid: number,
    offset: string,
    fallbackAuthorName: string,
    fallbackAuthorFace: string
  ): Promise<FilteredDynamicPageStep> {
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
      return {
        items: [],
        rawCount: 0,
        offset: '',
        hasMore: false,
        error: opRes.message !== '' ? opRes.message : '加载 UP 动态失败',
        noData: false
      };
    }
    const opData: Record<string, Object> | null = asObj(opRes.raw['data']);
    if (opData === null) {
      return { items: [], rawCount: 0, offset: '', hasMore: false, error: '', noData: true };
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
          const cu: string = Format.imgUrl(asStr(cov['url']), 640);
          if (cu !== '') {
            imgs.push(cu);
            rememberDynamicImageRatio(cu, asNum(cov['width'], 0), asNum(cov['height'], 0));
          }
        }
        const statObj: Record<string, Object> | null = asObj(obj['stat']);
        const authObj: Record<string, Object> | null = asObj(obj['author']);
        const opContent: string = normalizeDynamicBodyText(asStr(obj['content']));
        const opQa: DynamicQaJumpInfo | undefined = extractUpowerQaFromText(opContent, hostMid);
        const opHasCommercialUrl: boolean = hasCommercialUrlInText(opContent);
        const opIsLottery: boolean = isLotteryNoticeText(opContent) || isLotteryUrl(asStr(obj['jump_url']));
        opOut.push({
          id: oid,
          type: 'DYNAMIC_TYPE_OPUS',
          authorMid: hostMid,
          authorName: authObj !== null && asStr(authObj['name']) !== '' ? asStr(authObj['name']) : fallbackAuthorName,
          authorFace: authObj !== null && asStr(authObj['face']) !== ''
            ? Format.avatarUrl(asStr(authObj['face']), 120)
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
          isGoods: opHasCommercialUrl ? true : undefined,
          isChargeOnly: opQa !== undefined ? true : undefined,
          isLottery: opIsLottery ? true : undefined,
          upowerQa: opQa
        });
      }
    }
    return {
      items: HomeFilterEngine.filterDynamics(opOut, true),
      rawCount: opOut.length,
      offset: asStr(opData['offset']),
      hasMore: opData['has_more'] === true,
      error: '',
      noData: opOut.length === 0
    };
  }

  /** 拉取指定 UP 主空间的动态列表（登录优先全量空间流，412/游客无缝降级至 opus 空间动态） */
  static async fetchUpDynamics(
    hostMid: number,
    offset: string = '',
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = '',
    skipWbiSpace: boolean = false
  ): Promise<DynamicFeedPage> {
    if (hostMid <= 0) {
      return { items: [], offset: '', hasMore: false, error: '' };
    }
    if (!skipWbiSpace) {
      const collected: CollectedDynamicPagesResult = await collectFilteredDynamicPages(
        offset,
        1,
        3,
        async (reqOffset: string, _reqPage: number): Promise<FilteredDynamicPageStep> => {
          return await BiliDynamicApi.fetchUpSpaceFeedSinglePage(hostMid, reqOffset);
        }
      );
      if (collected.rawCount > 0) {
        return {
          items: collected.items,
          offset: collected.offset,
          hasMore: collected.hasMore,
          pageNum: collected.pageNum,
          rawCount: collected.rawCount,
          filteredAll: collected.filteredAll,
          error: ''
        };
      }
    }

    // 游客或 Web 空间流受 412 风控时，回退 B 站无风控 opus 空间动态接口，同样接入统一动态过滤与整页滤空补拉
    const opCollected: CollectedDynamicPagesResult = await collectFilteredDynamicPages(
      offset,
      1,
      3,
      async (reqOffset: string, _reqPage: number): Promise<FilteredDynamicPageStep> => {
        return await BiliDynamicApi.fetchUpOpusSinglePage(
          hostMid,
          reqOffset,
          fallbackAuthorName,
          fallbackAuthorFace
        );
      }
    );
    return {
      items: opCollected.items,
      offset: opCollected.offset,
      hasMore: opCollected.hasMore,
      pageNum: opCollected.pageNum,
      rawCount: opCollected.rawCount,
      filteredAll: opCollected.filteredAll,
      error: opCollected.error
    };
  }

  private static readonly RICH_PIC_CACHE_MAX: number = 96;
  private static readonly richPicCache: Map<string, string[]> = new Map<string, string[]>();

  static getCachedDynamicRichPics(rid: string): string[] | null {
    const clean: string = rid.trim();
    if (clean === '') {
      return null;
    }
    const hit: string[] | undefined = BiliDynamicApi.richPicCache.get(clean);
    return hit !== undefined && hit.length > 0 ? hit.slice() : null;
  }

  private static rememberDynamicRichPics(rid: string, urls: string[]): void {
    if (rid === '' || urls.length === 0) {
      return;
    }
    if (BiliDynamicApi.richPicCache.size >= BiliDynamicApi.RICH_PIC_CACHE_MAX && !BiliDynamicApi.richPicCache.has(rid)) {
      const oldest = BiliDynamicApi.richPicCache.keys().next();
      if (!oldest.done && oldest.value !== undefined) {
        BiliDynamicApi.richPicCache.delete(oldest.value);
      }
    }
    BiliDynamicApi.richPicCache.set(rid, urls.slice());
  }

  /**
   * 按需拉取动态内联「查看图片」节点（RICH_TEXT_NODE_TYPE_VIEW_PICTURE）关联的图片列表：
   * - 登录态优先走 `/x/polymer/web-dynamic/v1/detail/pic?id=<rid>&web_location=333.1368`；
   * - 游客态或接口失败/空回包时自动降级 `/x/polymer/web-dynamic/v1/detail?id=<rid>` 提取内联节点及正文配图；
   * - 结果做有界 LRU 缓存，二次点击零网络等待。
   */
  static async fetchDynamicRichPics(rid: string): Promise<string[]> {
    const clean: string = rid.trim();
    if (clean === '' || !/^\d+$/.test(clean)) {
      return [];
    }
    const cached: string[] | null = BiliDynamicApi.getCachedDynamicRichPics(clean);
    if (cached !== null) {
      return cached;
    }
    await BiliHttp.ensureBuvid();
    const hdr: Record<string, string> = { 'referer': 'https://t.bilibili.com/' + clean };
    if (BiliHttp.hasLoginCookie()) {
      const picParams: Record<string, string> = {
        'id': clean,
        'web_location': '333.1368'
      };
      let picRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail/pic',
        picParams,
        hdr
      );
      if (!picRes.ok || picRes.raw === null) {
        picRes = await BiliHttp.getWbiJson(
          BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail/pic',
          picParams,
          hdr
        );
      }
      if (picRes.ok && picRes.raw !== null) {
        const urls: string[] = parseDetailPicApiResponse(picRes.raw);
        if (urls.length > 0) {
          BiliDynamicApi.rememberDynamicRichPics(clean, urls);
          return urls;
        }
      }
    }

    const detailParams: Record<string, string> = {
      'id': clean,
      'timezone_offset': '-480',
      'features': DYN_FEED_FEATURES
    };
    let detRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail',
      detailParams,
      hdr
    );
    if (!detRes.ok || detRes.raw === null) {
      detRes = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/polymer/web-dynamic/v1/detail',
        detailParams,
        hdr
      );
    }
    if (detRes.ok && detRes.raw !== null) {
      const dataObj: Record<string, Object> | null = asObj(detRes.raw['data']);
      const itemObj: Record<string, Object> | null = dataObj !== null ? asObj(dataObj['item']) : null;
      const urls: string[] = extractAllPicsFromDynamicItemRaw(itemObj);
      if (urls.length > 0) {
        BiliDynamicApi.rememberDynamicRichPics(clean, urls);
        return urls;
      }
    }
    return [];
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

  private static delayThumbMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  /**
   * 动态点赞 / 取消点赞（结构化结果）：
   * - 视频投稿/动态视频（DYNAMIC_TYPE_AV）优先走稿件点赞链路（archive/like + 65006/65004 幂等 + App 端兜底），
   *   彻底规避 /x/dynamic/feed/dyn/thumb 对动态视频返回 code=0 却服务端静默丢弃的问题；
   * - 非视频动态走 /x/dynamic/feed/dyn/thumb（补齐 ensureBuvid + Origin/Referer + 瞬时重试），
   *   若遇风控/网关异常自动兜底至 api.vc.bilibili.com/dynamic_like/v1/dynamic_like/thumb。
   */
  static async thumbDynamicDetailed(target: DynamicThumbTarget, like: boolean): Promise<DynamicThumbResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号', liked: !like };
    }
    const cleanDynId: string = target.dynId.trim();
    const cleanBv: string = (target.videoBvid ?? '').trim();
    const cleanAid: number = (target.videoAid !== undefined && Number.isFinite(target.videoAid) && target.videoAid > 0)
      ? Math.floor(target.videoAid)
      : 0;

    if (shouldUseArchiveLikeForDynamic(target)) {
      const avRes: VideoActionResult = await BiliVideoActionApi.likeVideoDetailed(cleanBv, like, cleanAid);
      if (avRes.ok) {
        const finalLiked: boolean = avRes.liked !== undefined ? avRes.liked : like;
        DiagLog.record('DYN_LIKE', 'archive_ok id=' + cleanDynId + ' bvid=' + cleanBv +
          ' like=' + (finalLiked ? '1' : '0') + ' synced=' + (avRes.alreadySynced === true ? '1' : '0'));
        return {
          ok: true,
          code: avRes.code,
          message: '',
          liked: finalLiked,
          alreadySynced: avRes.alreadySynced === true,
          route: 'archive'
        };
      }
      if (avRes.code !== 10003 || cleanDynId === '') {
        DiagLog.record('DYN_LIKE', 'archive_fail id=' + cleanDynId + ' bvid=' + cleanBv +
          ' code=' + String(avRes.code) + ' msg=' + avRes.message);
        return {
          ok: false,
          code: avRes.code,
          message: avRes.message !== '' ? avRes.message : '点赞操作失败，请稍后重试',
          liked: !like,
          route: 'archive'
        };
      }
    }

    if (cleanDynId === '') {
      return { ok: false, code: -400, message: '动态 ID 缺失，无法点赞', liked: !like };
    }
    await BiliHttp.ensureBuvid();
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      DiagLog.record('DYN_LIKE', 'fail_no_csrf id=' + cleanDynId);
      return { ok: false, code: -111, message: '登录校验失效，请重新登录', liked: !like };
    }
    const payload: DynThumbPayload = { dyn_id_str: cleanDynId, up: like ? 1 : 2, spmid: '333.1365.0.0' };
    const dynHeaders: Record<string, string> = {
      'referer': 'https://t.bilibili.com/',
      'origin': 'https://t.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.postJson(
      BILI_API_BASE + '/x/dynamic/feed/dyn/thumb',
      payload,
      { 'csrf': csrf },
      dynHeaders
    );
    if (!res.ok && (res.statusCode === 0 || res.statusCode >= 500)) {
      await BiliDynamicApi.delayThumbMs(250);
      await BiliHttp.ensureBuvid();
      res = await BiliHttp.postJson(
        BILI_API_BASE + '/x/dynamic/feed/dyn/thumb',
        payload,
        { 'csrf': csrf },
        dynHeaders
      );
    }
    if (res.ok) {
      return { ok: true, code: 0, message: '', liked: like, alreadySynced: false, route: 'dyn_web' };
    }

    const shouldTryVcFallback: boolean =
      res.code === -352 ||
      res.code === -412 ||
      res.statusCode === 412 ||
      res.code === 4100001 ||
      res.statusCode === 0 ||
      res.statusCode >= 500;
    if (shouldTryVcFallback) {
      const form: Record<string, string> = {
        'dynamic_id': cleanDynId,
        'up': like ? '1' : '2',
        'csrf': csrf,
        'csrf_token': csrf
      };
      const uid: number = BiliHttp.cookieMid();
      if (uid > 0) {
        form['uid'] = String(uid);
      }
      const vcRes: HttpJsonResult = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/dynamic_like/v1/dynamic_like/thumb',
        form,
        undefined,
        dynHeaders
      );
      if (vcRes.ok) {
        DiagLog.record('DYN_LIKE', 'vc_fallback_ok id=' + cleanDynId + ' like=' + (like ? '1' : '0') +
          ' webCode=' + String(res.code));
        return { ok: true, code: 0, message: '', liked: like, alreadySynced: false, route: 'dyn_vc' };
      }
    }

    const errMsg: string = mapDynamicThumbErrorMessage(res);
    DiagLog.record('DYN_LIKE', 'fail id=' + cleanDynId + ' like=' + (like ? '1' : '0') +
      ' http=' + String(res.statusCode) + ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg, liked: !like, route: 'dyn_web' };
  }

  static async thumbDynamic(dynId: string, like: boolean): Promise<boolean> {
    const res: DynamicThumbResult = await BiliDynamicApi.thumbDynamicDetailed({ dynId: dynId }, like);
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
    await BiliHttp.ensureBuvid();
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
      { 'referer': 'https://t.bilibili.com/', 'origin': 'https://t.bilibili.com' }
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
}
