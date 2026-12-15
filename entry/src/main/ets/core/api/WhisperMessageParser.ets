import { ParsedBiliLink, parseBiliLink } from '../../common/BiliLinkParser';
import { Format } from '../../common/Format';
import { WhisperCardPayload, WhisperSubCardItem } from '../../common/Types';
import { avToBv, bvToAv } from '../net/Md5';
import { asNum, asObj, asStr } from './BiliApiJson';

/**
 * 纯逻辑私信消息体解析引擎（零 UI 依赖，可在 HarmonyOS 与 Node 单测中同构执行）：
 * - 完整覆盖 B 站私信全部常见消息类型：
 *   1(纯文本) / 2(图片) / 4(旧分享) / 5(撤回) / 6(自定义表情) / 7(分享卡片 V2: 视频/国创/番剧ep与ss/专栏/直播/动态/相簿) /
 *   10(结构化通知含 jump_uri_config 与 biz_content) / 11(UP 主投稿推送含 attach_msg 对象与失效识别) /
 *   12(专栏推送) / 13(图片跳转卡) / 14(异形分享卡含 source 字符串与 sourceID) /
 *   16(被关注自动推送往期多视频 sub_cards) / 18(系统提示 JSON 数组)。
 */
export interface ParsedWhisperContent {
  text: string;
  summary: string;
  card?: WhisperCardPayload;
}

interface ResolvedVideoRef {
  bvid: string;
  aid: number;
}

interface ResolvedBangumiRef {
  epId: number;
  seasonId: number;
}

function normalizeJumpUrl(u: string): string {
  const c: string = u.trim();
  if (c === '') {
    return '';
  }
  if (c.startsWith('//')) {
    return 'https:' + c;
  }
  return c;
}

function normalizeBvidToken(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '';
  }
  const exact: RegExpMatchArray | null = clean.match(/BV1[0-9A-Za-z]{9}/);
  if (exact !== null && exact.length > 0) {
    return exact[0];
  }
  const ci: RegExpMatchArray | null = clean.match(/(?:^|[^0-9A-Za-z])(bv1[0-9A-Za-z]{9})(?:$|[^0-9A-Za-z])/i);
  if (ci !== null && ci.length > 1) {
    return 'BV1' + ci[1].substring(3);
  }
  return '';
}

function extractVideoRefFromUrl(rawUrl: string): ResolvedVideoRef {
  const clean: string = normalizeJumpUrl(rawUrl);
  if (clean === '') {
    return { bvid: '', aid: 0 };
  }
  const directBv: string = normalizeBvidToken(clean);
  if (directBv !== '') {
    return { bvid: directBv, aid: bvToAv(directBv) };
  }
  const parsed: ParsedBiliLink | null = parseBiliLink(clean);
  if (parsed !== null && parsed.kind === 'video') {
    const bvid: string = parsed.bvid !== '' ? parsed.bvid : (parsed.aid > 0 ? avToBv(parsed.aid) : '');
    const aid: number = parsed.aid > 0 ? parsed.aid : (bvid !== '' ? bvToAv(bvid) : 0);
    return { bvid: bvid, aid: aid };
  }
  return { bvid: '', aid: 0 };
}

function extractBangumiRefFromUrl(rawUrl: string): ResolvedBangumiRef {
  const clean: string = normalizeJumpUrl(rawUrl);
  if (clean === '') {
    return { epId: 0, seasonId: 0 };
  }
  const parsed: ParsedBiliLink | null = parseBiliLink(clean);
  if (parsed !== null && parsed.kind === 'bangumi') {
    return { epId: parsed.epId, seasonId: parsed.seasonId };
  }
  return { epId: 0, seasonId: 0 };
}

function extractRoomIdFromUrl(rawUrl: string): number {
  const clean: string = normalizeJumpUrl(rawUrl);
  if (clean === '') {
    return 0;
  }
  const parsed: ParsedBiliLink | null = parseBiliLink(clean);
  if (parsed !== null && parsed.kind === 'live' && parsed.roomId > 0) {
    return parsed.roomId;
  }
  return 0;
}

function extractAttachMsgText(rawVal: Object | undefined | null): string {
  if (rawVal === undefined || rawVal === null) {
    return '';
  }
  if (typeof rawVal === 'string') {
    return rawVal.trim();
  }
  const obj: Record<string, Object> | null = asObj(rawVal);
  if (obj !== null) {
    const content: string = asStr(obj['content'] ?? obj['text'] ?? obj['msg']).trim();
    if (content !== '') {
      return content;
    }
  }
  return '';
}

function pickStringField(obj: Record<string, Object>, keys: string[]): string {
  for (let i = 0; i < keys.length; i++) {
    const val: Object | undefined = obj[keys[i]];
    if (val === undefined || val === null || typeof val === 'object') {
      continue;
    }
    const s: string = asStr(val).trim();
    if (s !== '') {
      return s;
    }
  }
  return '';
}

function pickPositiveIntField(obj: Record<string, Object>, keys: string[]): number {
  for (let i = 0; i < keys.length; i++) {
    const v: number = asNum(obj[keys[i]], 0);
    if (v > 0) {
      return Math.floor(v);
    }
  }
  return 0;
}

function formatSubCardStat(rawText: string, iconType: number): string {
  const clean: string = rawText.trim();
  if (clean === '') {
    return '';
  }
  if (iconType === 1) {
    return clean + '播放';
  }
  if (iconType === 3) {
    return clean + '弹幕';
  }
  if (iconType === 5) {
    return clean + '收藏';
  }
  return clean;
}

function extractNotifyJumpUrl(parsed: Record<string, Object>): string {
  const cfgKeys: string[] = ['jump_uri_config', 'jump_uri_2_config', 'jump_uri_3_config'];
  for (let i = 0; i < cfgKeys.length; i++) {
    const cfg: Record<string, Object> | null = asObj(parsed[cfgKeys[i]]);
    if (cfg !== null) {
      const uri: string = normalizeJumpUrl(pickStringField(cfg, ['web_uri', 'android_uri', 'all_uri', 'iphone_uri', 'ipad_uri']));
      if (uri !== '') {
        return uri;
      }
    }
  }
  return normalizeJumpUrl(pickStringField(parsed, ['jump_uri', 'jump_url', 'jump_uri_2', 'jump_uri_3', 'url', 'link', 'uri']));
}

function parseSystemTipMessage(parsed: Record<string, Object>): ParsedWhisperContent {
  const rawArrStr: string = pickStringField(parsed, ['content', 'text']);
  const textParts: string[] = [];
  let firstJumpUrl: string = '';
  if (rawArrStr !== '') {
    try {
      const arrVal: Object = JSON.parse(rawArrStr) as Object;
      if (Array.isArray(arrVal)) {
        const list: Object[] = arrVal as Object[];
        for (let i = 0; i < list.length; i++) {
          const entry: Record<string, Object> | null = asObj(list[i]);
          if (entry === null) {
            continue;
          }
          const segText: string = pickStringField(entry, ['text', 'content']);
          if (segText !== '') {
            textParts.push(segText);
          }
          if (firstJumpUrl === '') {
            const jUrl: string = normalizeJumpUrl(pickStringField(entry, ['jump_url', 'jump_uri', 'url']));
            if (jUrl !== '') {
              firstJumpUrl = jUrl;
            }
          }
        }
      }
    } catch (_e) {
      // 非 JSON 数组时直接回落原始提示文本
    }
  }
  const merged: string = textParts.length > 0 ? textParts.join('') : (rawArrStr !== '' ? rawArrStr : '[系统提示]');
  const card: WhisperCardPayload = {
    kind: 'tip',
    badge: '系统提示',
    title: merged,
    subtitle: '',
    cover: '',
    bvid: '',
    aid: 0,
    url: firstJumpUrl,
    author: '',
    isSystemTip: true
  };
  return {
    text: merged,
    summary: merged,
    card: card
  };
}

function parseAutoReplyPushCard(parsed: Record<string, Object>): ParsedWhisperContent | null {
  const mainTitle: string = pickStringField(parsed, ['main_title', 'title', 'headline']);
  const replyContent: string = pickStringField(parsed, ['reply_content', 'replay_content', 'desc', 'text']);
  const rawSubCards: Object | undefined = parsed['sub_cards'];
  const subCards: WhisperSubCardItem[] = [];

  if (Array.isArray(rawSubCards)) {
    const arr: Object[] = rawSubCards as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item: Record<string, Object> | null = asObj(arr[i]);
      if (item === null) {
        continue;
      }
      const cardAid: number = pickPositiveIntField(item, ['card_id', 'aid', 'rid', 'id']);
      const jumpUrl: string = normalizeJumpUrl(pickStringField(item, ['jump_url', 'jump_uri', 'url']));
      let bvid: string = normalizeBvidToken(pickStringField(item, ['bvid']));
      let resolvedAid: number = cardAid;
      if (bvid === '' && jumpUrl !== '') {
        const urlRef: ResolvedVideoRef = extractVideoRefFromUrl(jumpUrl);
        if (urlRef.bvid !== '') {
          bvid = urlRef.bvid;
        }
        if (resolvedAid <= 0 && urlRef.aid > 0) {
          resolvedAid = urlRef.aid;
        }
      }
      if (bvid === '' && resolvedAid > 0) {
        bvid = avToBv(resolvedAid);
      }
      if (resolvedAid <= 0 && bvid !== '') {
        resolvedAid = bvToAv(bvid);
      }
      const coverUrl: string = Format.imgUrl(pickStringField(item, ['cover_url', 'cover', 'thumb', 'pic']), 480);
      const itemTitle: string = pickStringField(item, ['field1', 'title', 'headline']);
      const pubDate: string = pickStringField(item, ['field2', 'pub_date']);
      const stat1: string = formatSubCardStat(pickStringField(item, ['field3']), Math.floor(asNum(item['icon3'], 0)));
      const stat2: string = formatSubCardStat(pickStringField(item, ['field4']), Math.floor(asNum(item['icon4'], 0)));
      const finalUrl: string = jumpUrl !== ''
        ? jumpUrl
        : (bvid !== '' ? ('https://www.bilibili.com/video/' + bvid) : (resolvedAid > 0 ? ('https://www.bilibili.com/video/av' + String(resolvedAid)) : ''));
      if (itemTitle === '' && bvid === '' && finalUrl === '') {
        continue;
      }
      subCards.push({
        aid: resolvedAid,
        bvid: bvid,
        title: itemTitle !== '' ? itemTitle : (bvid !== '' ? bvid : '推荐视频'),
        cover: coverUrl,
        url: finalUrl,
        pubDate: pubDate,
        statPrimary: stat1,
        statSecondary: stat2
      });
    }
  }

  if (subCards.length === 0) {
    return null;
  }

  const first: WhisperSubCardItem = subCards[0];
  const resolvedTitle: string = mainTitle !== '' ? mainTitle : '更多宝藏内容';
  const summaryText: string = replyContent !== '' ? replyContent : ('[往期作品] ' + resolvedTitle);
  const card: WhisperCardPayload = {
    kind: 'video_list',
    badge: '往期作品',
    title: resolvedTitle,
    subtitle: replyContent !== resolvedTitle ? replyContent : '',
    cover: first.cover,
    bvid: first.bvid,
    aid: first.aid,
    url: first.url,
    author: pickStringField(parsed, ['author', 'uname', 'up_name']),
    subCards: subCards
  };
  return {
    text: resolvedTitle,
    summary: summaryText,
    card: card
  };
}

function parseShareCard(parsed: Record<string, Object>): ParsedWhisperContent {
  const source: number = Math.floor(asNum(parsed['source'], 0));
  const sourceDesc: string = pickStringField(parsed, ['source_desc']);
  const idNum: number = pickPositiveIntField(parsed, ['id', 'rid', 'aid']);
  const title: string = pickStringField(parsed, ['title', 'headline', 'content', 'text']);
  const subtitle: string = pickStringField(parsed, ['desc', 'summary']) || extractAttachMsgText(parsed['attach_msg']);
  const rawCover: string = pickStringField(parsed, ['thumb', 'cover', 'pic', 'pic_url', 'banner_url']);
  const cover: string = Format.imgUrl(rawCover, 640);
  const author: string = pickStringField(parsed, ['author', 'uname', 'name']);
  const authorMid: number = pickPositiveIntField(parsed, ['author_id', 'mid', 'uid']);
  const rawUrl: string = normalizeJumpUrl(pickStringField(parsed, ['url', 'jump_uri', 'jump_url', 'uri', 'link']));
  const durationSec: number = pickPositiveIntField(parsed, ['times', 'duration']);
  const viewCount: number = pickPositiveIntField(parsed, ['view', 'play']);
  const danmakuCount: number = pickPositiveIntField(parsed, ['danmaku']);

  const urlVideoRef: ResolvedVideoRef = extractVideoRefFromUrl(rawUrl);
  const urlBangumiRef: ResolvedBangumiRef = extractBangumiRefFromUrl(rawUrl);
  const urlRoomId: number = extractRoomIdFromUrl(rawUrl);

  let bvid: string = normalizeBvidToken(pickStringField(parsed, ['bvid']));
  if (bvid === '' && urlVideoRef.bvid !== '') {
    bvid = urlVideoRef.bvid;
  }

  const isBangumiShare: boolean = source === 16 || source === 7 || source === 17 ||
    urlBangumiRef.epId > 0 || urlBangumiRef.seasonId > 0 ||
    rawUrl.indexOf('/bangumi/play/') >= 0;
  const isArticleShare: boolean = source === 6 || rawUrl.indexOf('/read/cv') >= 0 || rawUrl.indexOf('/read/mobile') >= 0;
  const isLiveShare: boolean = source === 4 || source === 14 || urlRoomId > 0 || rawUrl.indexOf('live.bilibili.com') >= 0;
  const isDynamicShare: boolean = source === 11 || source === 2 ||
    rawUrl.indexOf('/opus/') >= 0 || rawUrl.indexOf('t.bilibili.com') >= 0 || rawUrl.indexOf('/dynamic/') >= 0;
  const isVideoShare: boolean = !isBangumiShare && !isArticleShare && !isLiveShare && !isDynamicShare &&
    (source === 5 || source === 9 || bvid !== '' || urlVideoRef.aid > 0 ||
      rawUrl.indexOf('/video/') >= 0 || rawUrl.indexOf('bilibili://video/') === 0 ||
      (source === 0 && idNum > 0));

  let aid: number = 0;
  if (isVideoShare) {
    aid = idNum > 0 ? idNum : urlVideoRef.aid;
    if (bvid === '' && aid > 0) {
      bvid = avToBv(aid);
    }
    if (aid <= 0 && bvid !== '') {
      aid = bvToAv(bvid);
    }
  }

  let kind: string = 'share';
  let badge: string = '分享';
  let resolvedUrl: string = rawUrl;
  let epId: number = 0;
  let seasonId: number = 0;
  let roomId: number = 0;
  let articleId: string = '';
  let dynamicId: string = '';

  if (isVideoShare) {
    kind = 'share';
    badge = source === 9 ? '国创分享' : '视频分享';
    if (resolvedUrl === '' && bvid !== '') {
      resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
    } else if (resolvedUrl === '' && aid > 0) {
      resolvedUrl = 'https://www.bilibili.com/video/av' + String(aid);
    }
  } else if (isBangumiShare) {
    kind = 'share';
    badge = sourceDesc !== '' ? sourceDesc : '番剧分享';
    if (urlBangumiRef.epId > 0) {
      epId = urlBangumiRef.epId;
    }
    if (urlBangumiRef.seasonId > 0) {
      seasonId = urlBangumiRef.seasonId;
    }
    if (epId <= 0 && seasonId <= 0 && idNum > 0) {
      if (source === 7) {
        seasonId = idNum;
      } else {
        epId = idNum;
      }
    }
    if (resolvedUrl === '') {
      if (epId > 0) {
        resolvedUrl = 'https://www.bilibili.com/bangumi/play/ep' + String(epId);
      } else if (seasonId > 0) {
        resolvedUrl = 'https://www.bilibili.com/bangumi/play/ss' + String(seasonId);
      }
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
    roomId = urlRoomId > 0 ? urlRoomId : idNum;
    if (resolvedUrl === '' && roomId > 0) {
      resolvedUrl = 'https://live.bilibili.com/' + String(roomId);
    }
  } else if (isDynamicShare) {
    kind = 'notice';
    badge = source === 2 ? '相簿分享' : '动态分享';
    dynamicId = idNum > 0 ? String(idNum) : '';
    if (resolvedUrl === '' && dynamicId !== '') {
      resolvedUrl = 'https://www.bilibili.com/opus/' + dynamicId;
    }
  }

  const invalidFlag: boolean = parsed['is_invalid'] === true ||
    parsed['invalid'] === true ||
    title === '已失效视频' ||
    (bvid === '' && aid <= 0 && epId <= 0 && seasonId <= 0 && roomId <= 0 && resolvedUrl === '' && idNum <= 0);

  const card: WhisperCardPayload = {
    kind: kind,
    badge: badge,
    title: title !== '' ? title : (invalidFlag ? '已失效内容' : badge),
    subtitle: subtitle !== title ? subtitle : '',
    cover: cover,
    bvid: bvid,
    aid: aid,
    epId: epId > 0 ? epId : undefined,
    seasonId: seasonId > 0 ? seasonId : undefined,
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

/**
 * 解析单条私信记录的 `msg_type` 与原始 JSON `content`，产出聊天正文、会话列表摘要及结构化富媒体卡片载荷。
 */
export function parseWhisperMessageContent(msgType: number, rawC: string): ParsedWhisperContent {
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

  // msg_type=1：纯文本
  if (msgType === 1) {
    const plain: string = pickStringField(parsed, ['content', 'text', 'title']);
    return {
      text: plain !== '' ? plain : '[消息]',
      summary: plain !== '' ? plain : '[消息]'
    };
  }

  // msg_type=2：图片消息；msg_type=6：自定义表情消息（结构同图片）
  if (msgType === 2 || msgType === 6) {
    const rawImg: string = pickStringField(parsed, ['url', 'pic_url', 'img_url', 'src', 'cover']);
    const fullImg: string = Format.imgUrl(rawImg, 0);
    const thumbImg: string = Format.imgUrl(rawImg, 640);
    const imgW: number = pickPositiveIntField(parsed, ['width', 'w']);
    const imgH: number = pickPositiveIntField(parsed, ['height', 'h']);
    const label: string = msgType === 6 ? '表情' : '图片';
    if (thumbImg !== '') {
      const card: WhisperCardPayload = {
        kind: 'image',
        badge: label,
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
      return { text: '[' + label + '消息]', summary: '[' + label + ']', card: card };
    }
    return { text: '[' + label + '消息]', summary: '[' + label + ']' };
  }

  // msg_type=18：系统提示消息（content 为序列化的 JSON 数组）
  if (msgType === 18) {
    return parseSystemTipMessage(parsed);
  }

  // msg_type=11：UP 主视频投稿推送
  if (msgType === 11) {
    const title: string = pickStringField(parsed, ['title', 'headline', 'content', 'text']);
    const attachText: string = extractAttachMsgText(parsed['attach_msg']);
    const descText: string = pickStringField(parsed, ['desc', 'summary']);
    const subtitle: string = attachText !== '' ? attachText : descText;
    const rawCover: string = pickStringField(parsed, ['cover', 'thumb', 'pic', 'pic_url']);
    const cover: string = Format.imgUrl(rawCover, 640);
    let aid: number = pickPositiveIntField(parsed, ['rid', 'aid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStringField(parsed, ['url', 'jump_uri', 'jump_url', 'uri', 'link']));
    const urlRef: ResolvedVideoRef = extractVideoRefFromUrl(rawUrl);
    let bvid: string = normalizeBvidToken(pickStringField(parsed, ['bvid']));
    if (bvid === '' && urlRef.bvid !== '') {
      bvid = urlRef.bvid;
    }
    if (aid <= 0 && urlRef.aid > 0) {
      aid = urlRef.aid;
    }
    if (bvid === '' && aid > 0) {
      bvid = avToBv(aid);
    }
    if (aid <= 0 && bvid !== '') {
      aid = bvToAv(bvid);
    }
    const durationSec: number = pickPositiveIntField(parsed, ['times', 'duration']);
    const viewCount: number = pickPositiveIntField(parsed, ['view', 'play', 'views']);
    const danmakuCount: number = pickPositiveIntField(parsed, ['danmaku', 'dm']);
    const author: string = pickStringField(parsed, ['author', 'uname', 'up_name', 'name']);
    const authorMid: number = pickPositiveIntField(parsed, ['author_id', 'up_mid', 'uid', 'mid']);
    // B 站失效稿件实时刷新后 title='' 且 times=0 且 cover=''；需区分仅含 rid+type+attach_msg 的精简有效包（此时 title 键缺失）
    const hasExplicitEmptyDeletedFields: boolean = parsed['title'] === '' &&
      parsed['times'] === 0 &&
      cover === '';
    const invalidFlag: boolean = parsed['is_invalid'] === true ||
      parsed['invalid'] === true ||
      asNum(parsed['state'], 0) < 0 ||
      title === '已失效视频' ||
      hasExplicitEmptyDeletedFields ||
      (bvid === '' && aid <= 0 && rawUrl === '');
    const resolvedUrl: string = rawUrl !== ''
      ? rawUrl
      : (bvid !== '' ? ('https://www.bilibili.com/video/' + bvid) : (aid > 0 ? ('https://www.bilibili.com/video/av' + String(aid)) : ''));
    const card: WhisperCardPayload = {
      kind: 'video_push',
      badge: '视频投稿',
      title: title !== '' ? title : (invalidFlag ? '已失效视频' : (bvid !== '' ? bvid : '视频投稿')),
      subtitle: subtitle !== title ? subtitle : '',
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
    const labelText: string = title !== '' ? title : (invalidFlag ? '已失效视频' : '[视频投稿]');
    return {
      text: labelText,
      summary: '[视频投稿] ' + labelText,
      card: card
    };
  }

  // msg_type=7 / msg_type=4：分享卡片（视频 / 国创 / 番剧 / 专栏 / 动态 / 相簿 / 直播等）
  if (msgType === 7 || msgType === 4) {
    return parseShareCard(parsed);
  }

  // msg_type=12：专栏推送
  if (msgType === 12) {
    const title: string = pickStringField(parsed, ['title', 'headline', 'content']);
    const attachText: string = extractAttachMsgText(parsed['attach_msg']);
    const summaryRaw: string = pickStringField(parsed, ['summary', 'desc', 'text']);
    const summaryText: string = summaryRaw !== '' ? summaryRaw : attachText;
    let rawCover: string = pickStringField(parsed, ['banner_url', 'cover', 'thumb', 'pic_url', 'pic']);
    if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
      const imgs: Object[] = parsed['image_urls'] as Object[];
      if (imgs.length > 0) {
        rawCover = asStr(imgs[0]).trim();
      }
    }
    const rid: number = pickPositiveIntField(parsed, ['rid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStringField(parsed, ['url', 'jump_uri', 'jump_url']));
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
      author: pickStringField(parsed, ['author', 'uname'])
    };
    const showTitle: string = title !== '' ? title : '专栏推送';
    return {
      text: '[专栏] ' + showTitle,
      summary: '[专栏] ' + showTitle,
      card: card
    };
  }

  // msg_type=16：被关注时的自动推送消息（含 sub_cards 往期视频列表）
  if (msgType === 16 || Array.isArray(parsed['sub_cards'])) {
    const autoPush: ParsedWhisperContent | null = parseAutoReplyPushCard(parsed);
    if (autoPush !== null) {
      return autoPush;
    }
  }

  // msg_type=10 / 13 / 14 / 其他结构化推送、通知、图片卡与异形分享卡
  const rawTitle: string = pickStringField(parsed, ['title', 'main_title', 'headline', 'reply_title']);
  let bodyText: string = pickStringField(parsed, ['text', 'content', 'desc', 'summary', 'reply_content', 'replay_content']);
  if (bodyText === '') {
    bodyText = extractAttachMsgText(parsed['attach_msg']);
  }
  if (bodyText === '' && Array.isArray(parsed['modules'])) {
    const mods: Object[] = parsed['modules'] as Object[];
    const modParts: string[] = [];
    for (let mi = 0; mi < mods.length; mi++) {
      const mo: Record<string, Object> | null = asObj(mods[mi]);
      if (mo !== null) {
        const mt: string = pickStringField(mo, ['title']);
        const md: string = pickStringField(mo, ['detail', 'text', 'content']);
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

  let rawCover: string = pickStringField(parsed, ['cover', 'pic_url', 'pic', 'thumb', 'image', 'img_url', 'banner_url']);
  if (rawCover === '') {
    const bizObj: Record<string, Object> | null = asObj(parsed['biz_content']);
    if (bizObj !== null) {
      rawCover = pickStringField(bizObj, ['cover', 'backup_cover']);
    }
  }
  if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
    const imgs: Object[] = parsed['image_urls'] as Object[];
    if (imgs.length > 0) {
      rawCover = asStr(imgs[0]).trim();
    }
  }
  const cover: string = Format.imgUrl(rawCover, 640);
  const rawUrl: string = msgType === 10
    ? extractNotifyJumpUrl(parsed)
    : normalizeJumpUrl(pickStringField(parsed, ['jump_uri', 'jump_url', 'url', 'link', 'uri']));
  const sourceLabel: string = pickStringField(parsed, ['source']);
  const sourceIdNum: number = pickPositiveIntField(parsed, ['sourceID', 'source_id']);

  const urlVideoRef: ResolvedVideoRef = extractVideoRefFromUrl(rawUrl);
  const urlBangumiRef: ResolvedBangumiRef = extractBangumiRefFromUrl(rawUrl);
  const urlRoomId: number = extractRoomIdFromUrl(rawUrl);

  let bvid: string = normalizeBvidToken(pickStringField(parsed, ['bvid']));
  if (bvid === '' && urlVideoRef.bvid !== '') {
    bvid = urlVideoRef.bvid;
  }
  const explicitRoomId: number = pickPositiveIntField(parsed, ['room_id', 'roomid']);
  const ridNum: number = pickPositiveIntField(parsed, ['rid', 'aid', 'id', 'sourceID', 'source_id']);
  const isLiveCard: boolean = explicitRoomId > 0 || urlRoomId > 0 ||
    sourceLabel === '直播' || rawUrl.indexOf('live.bilibili.com') >= 0;
  const resolvedRoomId: number = explicitRoomId > 0
    ? explicitRoomId
    : (urlRoomId > 0 ? urlRoomId : (isLiveCard ? sourceIdNum : 0));
  const isBangumiCard: boolean = !isLiveCard &&
    (urlBangumiRef.epId > 0 || urlBangumiRef.seasonId > 0 || sourceLabel === '番剧');
  const isVideoCard: boolean = !isLiveCard && !isBangumiCard && (
    bvid !== '' ||
    urlVideoRef.aid > 0 ||
    (msgType === 14 && (sourceLabel === '视频' || rawUrl.indexOf('/video/') >= 0 || rawUrl.indexOf('bilibili://video/') === 0))
  );
  let videoAid: number = isVideoCard ? (urlVideoRef.aid > 0 ? urlVideoRef.aid : ridNum) : 0;
  if (isVideoCard && bvid === '' && videoAid > 0) {
    bvid = avToBv(videoAid);
  }
  if (isVideoCard && videoAid <= 0 && bvid !== '') {
    videoAid = bvToAv(bvid);
  }

  const hasCardSignals: boolean = isLiveCard || isBangumiCard || isVideoCard || rawTitle !== '' || cover !== '' || rawUrl !== '' ||
    msgType === 10 || msgType === 13 || msgType === 14 || msgType === 16;

  if (hasCardSignals && (rawTitle !== '' || cover !== '' || rawUrl !== '' || bvid !== '' || resolvedRoomId > 0)) {
    let kind: string = 'notice';
    let badge: string = msgType === 10
      ? '通知'
      : (msgType === 13 ? '图片卡片' : (msgType === 16 ? '精选推送' : (sourceLabel !== '' ? sourceLabel : '消息卡片')));
    let resolvedUrl: string = rawUrl;
    let epId: number = urlBangumiRef.epId;
    let seasonId: number = urlBangumiRef.seasonId;
    if (isLiveCard) {
      kind = 'live';
      badge = '直播';
      if (resolvedUrl === '' && resolvedRoomId > 0) {
        resolvedUrl = 'https://live.bilibili.com/' + String(resolvedRoomId);
      }
    } else if (isBangumiCard) {
      kind = 'share';
      badge = '番剧分享';
      if (resolvedUrl === '') {
        if (epId > 0) {
          resolvedUrl = 'https://www.bilibili.com/bangumi/play/ep' + String(epId);
        } else if (seasonId > 0) {
          resolvedUrl = 'https://www.bilibili.com/bangumi/play/ss' + String(seasonId);
        }
      }
    } else if (isVideoCard) {
      kind = msgType === 14 ? 'share' : 'video_push';
      badge = msgType === 14 ? '视频分享' : (msgType === 16 ? '往期视频' : '视频推送');
      if (resolvedUrl === '' && bvid !== '') {
        resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
      }
    }
    const cardTitle: string = rawTitle !== '' ? rawTitle : (bodyText !== '' ? bodyText : badge);
    const cardSub: string = (rawTitle !== '' && bodyText !== '' && bodyText !== rawTitle) ? bodyText : '';
    const durSec: number = pickPositiveIntField(parsed, ['times', 'duration']);
    const card: WhisperCardPayload = {
      kind: kind,
      badge: badge,
      title: cardTitle,
      subtitle: cardSub,
      cover: cover,
      bvid: bvid,
      aid: videoAid,
      epId: epId > 0 ? epId : undefined,
      seasonId: seasonId > 0 ? seasonId : undefined,
      roomId: resolvedRoomId > 0 ? resolvedRoomId : undefined,
      url: resolvedUrl,
      author: pickStringField(parsed, ['author', 'uname', 'up_name']),
      durationSec: durSec > 0 ? durSec : undefined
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
