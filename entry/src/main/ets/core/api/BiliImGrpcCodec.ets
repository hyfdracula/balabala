import { WhisperSessionItem } from '../../common/Types';
import { avToBv, bvToAv } from '../net/Md5';
import { asNum, asObj, asStr } from './BiliApiJson';
import {
  appendBytesField,
  appendIntField,
  appendStringField,
  appendVarintField,
  ByteSliceResult,
  decodeGrpcStatusFromHeaders,
  decodeUtf8Pure,
  GrpcStatusDecoded,
  GrpcUnframeResult,
  readLengthDelimited,
  readVarint,
  skipWireField,
  toSafeNumber,
  unframeGrpcPayload,
  VarintReadResult
} from './BiliReplyGrpcCodec';

/**
 * 零依赖纯 ArkTS B 站私信 IM gRPC 线协议编解码与卡片分享规则：
 * - 零 HarmonyOS SDK 导入，可在 HarmonyOS 运行期与 Node 单元测试中完全一致执行；
 * - 覆盖 `bilibili.im.interface.v1.ImInterface`（注意单数 `interface`）的 `SendMsg` / `ShareList`；
 * - 解决 Web HTTP `/web_im/v1/web_im/send_msg` 仅允许 `msg_type=1/2/5`、拒收 `msg_type=7` 分享卡片的协议根因；
 * - 统一封装视频/番剧卡片负载规范化、可转发好友列表筛选合并与私信业务错误码映射。
 */

// 官方原生 gRPC 网关 `grpc.biliapi.net` 置为主域名，`app.bilibili.com` 作为故障降级备域名：
// 实测 `app.bilibili.com` 在 HTTP/2（鸿蒙 rcp 默认 ALPN 协商 h2）下会被 OpenResty WAF 直接返回
// `grpc-status: 9 / grpc-message: request was banned / x-sec-request-id`，导致 ShareList 与 SendMsg 均被拦截；
// 而 `grpc.biliapi.net`（Tengine 原生 gRPC 网关）在 HTTP/2 下可稳定直达 IM 后端，与评论/搜索 gRPC 保持一致。
export const BILI_IM_GRPC_PRIMARY_BASE: string = 'https://grpc.biliapi.net';
export const BILI_IM_GRPC_FALLBACK_BASE: string = 'https://app.bilibili.com';
export const BILI_GRPC_IM_SEND_MSG: string = '/bilibili.im.interface.v1.ImInterface/SendMsg';
export const BILI_GRPC_IM_SHARE_LIST: string = '/bilibili.im.interface.v1.ImInterface/ShareList';

export const IM_MSG_TYPE_TEXT: number = 1;
export const IM_MSG_TYPE_PIC: number = 2;
export const IM_MSG_TYPE_RECALL: number = 5;
export const IM_MSG_TYPE_SHARE_V2: number = 7;

// B 站私信表情协议版本：0 或缺省会触发服务端旧版兼容逻辑，将 [doge]/[微笑]/[大哭] 等小黄脸（黄豆）自动改写为 [tv_*] 小电视；
// 文本消息必须固定传 1（新版表情协议），与官方 App gRPC 及 message.bilibili.com Web 端保持一致。
export const IM_NEW_FACE_VERSION: number = 1;

export const IM_SHARE_SOURCE_VIDEO: number = 5;
export const IM_SHARE_SOURCE_BANGUMI_SEASON: number = 7;
export const IM_SHARE_SOURCE_BANGUMI_EP: number = 16;

export interface WhisperSendResult {
  ok: boolean;
  code: number;
  message: string;
  msgKey: string;
  via: string;
  extraTextOk?: boolean;
}

export interface ImSendMsgReqParams {
  senderUid: number;
  receiverId: number;
  receiverType?: number;
  msgType: number;
  content: string;
  timestampSec: number;
  devId: string;
  newFaceVersion?: number;
}

export interface ImEmotionInfo {
  text: string;
  url: string;
  size: number;
  gifUrl: string;
}

export interface WhisperEmoteRegPayload {
  pairs: Record<string, string>;
  largeTokens: string[];
}

export interface ImSendMsgReplyDecoded {
  msgKey: string;
  msgContent: string;
  seqno: string;
  eInfos: ImEmotionInfo[];
}

export interface ImShareSessionRaw {
  talkerId: number;
  talkerUname: string;
  talkerIcon: string;
  officialType: number;
}

export interface ImShareRelationCandidate {
  mid: number;
  uname: string;
  face: string;
}

export interface WhisperVideoCardBuildInput {
  aid: number;
  bvid: string;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  isBangumi: boolean;
  epId: number;
  seasonId?: number;
}

export interface WhisperVideoCardBuildResult {
  ok: boolean;
  cardId: number;
  bvid: string;
  source: number;
  contentJson: string;
  errorMsg: string;
}

function randomHexUpper(len: number): string {
  const hex: string = '0123456789ABCDEF';
  let out: string = '';
  for (let i = 0; i < len; i++) {
    out += hex.charAt(Math.floor(Math.random() * 16));
  }
  return out;
}

/** 生成标准 RFC 4122 UUIDv4（大写），供 B 站 IM gRPC 与 Web send_msg 的 dev_id 使用 */
export function generateImDevId(): string {
  const variantHex: string = '89AB';
  const vChar: string = variantHex.charAt(Math.floor(Math.random() * 4));
  return randomHexUpper(8) + '-' +
    randomHexUpper(4) + '-4' +
    randomHexUpper(3) + '-' +
    vChar + randomHexUpper(3) + '-' +
    randomHexUpper(12);
}

/** 规范化分享卡片封面链接：补齐 https 并剥离 @640w.webp 等缩略后缀，确保官方客户端清晰渲染 */
export function normalizeShareThumbUrl(rawCover: string): string {
  let u: string = rawCover.trim();
  if (u === '') {
    return '';
  }
  if (u.startsWith('//')) {
    u = 'https:' + u;
  } else if (u.startsWith('http://')) {
    u = 'https://' + u.substring(7);
  }
  if (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0) {
    const atIdx: number = u.lastIndexOf('@');
    const slashIdx: number = u.lastIndexOf('/');
    if (atIdx > slashIdx) {
      u = u.substring(0, atIdx);
    }
  }
  return u;
}

/** 构造规范化分享头像地址（纯函数，无 SDK 依赖） */
export function normalizeShareAvatarUrl(rawFace: string): string {
  const clean: string = normalizeShareThumbUrl(rawFace);
  if (clean === '') {
    return '';
  }
  if (clean.indexOf('@') < 0 && clean.indexOf('?') < 0 && clean.indexOf('#') < 0 &&
    (clean.indexOf('hdslb.com') >= 0 || clean.indexOf('biliimg.com') >= 0)) {
    return clean + '@100w.webp';
  }
  return clean;
}

/**
 * 构造 B 站私信视频/番剧分享卡片 JSON 负载（msg_type = 7 / EN_MSG_TYPE_SHARE_V2）：
 * - 投稿视频（source = 5）：当 aid 缺失时自动通过 bvToAv(bvid) 反推，bvid 缺失时通过 avToBv(aid) 补全；
 * - 番剧/影视剧集（source = 16）：使用 epId 作为 id，并补齐 source_desc 与官方播放链接；
 * - 番剧整季兜底（source = 7）：无 epId 但有 seasonId 时使用 seasonId 作为 id 并生成 ss 链接；
 * - 封面剥离缩略后缀，确保收件方官方 App 与 BalaBala 均以富媒体视频卡片渲染。
 */
export function buildWhisperVideoCardContent(input: WhisperVideoCardBuildInput): WhisperVideoCardBuildResult {
  const safeEpId: number = Number.isFinite(input.epId) && input.epId > 0 ? Math.floor(input.epId) : 0;
  const safeSeasonId: number = (input.seasonId !== undefined && Number.isFinite(input.seasonId) && input.seasonId > 0)
    ? Math.floor(input.seasonId)
    : 0;
  const isBangumiEp: boolean = input.isBangumi && safeEpId > 0;
  const isBangumiSeason: boolean = input.isBangumi && !isBangumiEp && safeSeasonId > 0;
  const isBangumiCard: boolean = isBangumiEp || isBangumiSeason;
  let cleanBv: string = input.bvid.trim();
  let resolvedAid: number = Number.isFinite(input.aid) && input.aid > 0 ? Math.floor(input.aid) : 0;
  if (!isBangumiCard) {
    if (resolvedAid <= 0 && cleanBv !== '') {
      const converted: number = bvToAv(cleanBv);
      if (converted > 0) {
        resolvedAid = converted;
      }
    }
    if (cleanBv === '' && resolvedAid > 0) {
      cleanBv = avToBv(resolvedAid);
    }
  }
  const source: number = isBangumiEp
    ? IM_SHARE_SOURCE_BANGUMI_EP
    : (isBangumiSeason ? IM_SHARE_SOURCE_BANGUMI_SEASON : IM_SHARE_SOURCE_VIDEO);
  const cardId: number = isBangumiEp ? safeEpId : (isBangumiSeason ? safeSeasonId : resolvedAid);
  if (cardId <= 0) {
    return {
      ok: false,
      cardId: 0,
      bvid: cleanBv,
      source: source,
      contentJson: '',
      errorMsg: '视频信息尚未就绪，请稍后重试'
    };
  }
  const cleanTitle: string = input.title.trim() !== ''
    ? input.title.trim()
    : (cleanBv !== ''
      ? cleanBv
      : (isBangumiEp ? ('ep' + String(cardId)) : (isBangumiSeason ? ('ss' + String(cardId)) : ('av' + String(cardId)))));
  const cleanThumb: string = normalizeShareThumbUrl(input.cover);
  const cleanAuthor: string = input.ownerName.trim();
  const cleanOwnerMid: number = Number.isFinite(input.ownerMid) && input.ownerMid > 0
    ? Math.floor(input.ownerMid)
    : 0;
  const targetUrl: string = isBangumiEp
    ? ('https://www.bilibili.com/bangumi/play/ep' + String(cardId))
    : (isBangumiSeason
      ? ('https://www.bilibili.com/bangumi/play/ss' + String(cardId))
      : ('https://www.bilibili.com/video/' + (cleanBv !== '' ? cleanBv : ('av' + String(cardId)))));

  const payload: Record<string, Object> = {};
  payload['id'] = cardId;
  payload['title'] = cleanTitle;
  payload['headline'] = cleanTitle;
  payload['source'] = source;
  if (isBangumiCard) {
    payload['source_desc'] = '番剧';
  }
  if (cleanThumb !== '') {
    payload['thumb'] = cleanThumb;
  }
  if (!isBangumiCard && cleanBv !== '') {
    payload['bvid'] = cleanBv;
  }
  if (cleanAuthor !== '') {
    payload['author'] = cleanAuthor;
  }
  if (cleanOwnerMid > 0) {
    payload['author_id'] = String(cleanOwnerMid);
  }
  payload['url'] = targetUrl;

  return {
    ok: true,
    cardId: cardId,
    bvid: cleanBv,
    source: source,
    contentJson: JSON.stringify(payload),
    errorMsg: ''
  };
}

/** 编码 `bilibili.im.interface.v1.ReqSendMsg` Protobuf 字节流 */
export function encodeImSendMsgReq(params: ImSendMsgReqParams): Uint8Array | null {
  if (!Number.isFinite(params.senderUid) || params.senderUid <= 0 ||
    !Number.isFinite(params.receiverId) || params.receiverId <= 0 ||
    !Number.isFinite(params.msgType) || params.msgType <= 0) {
    return null;
  }
  const cleanContent: string = params.content;
  if (cleanContent === '') {
    return null;
  }
  const receiverType: number = params.receiverType === 2 ? 2 : 1;
  const tsSec: number = Number.isFinite(params.timestampSec) && params.timestampSec > 0
    ? Math.floor(params.timestampSec)
    : Math.floor(Date.now() / 1000);
  const rawFaceVer: number = params.newFaceVersion !== undefined && Number.isFinite(params.newFaceVersion)
    ? Math.floor(params.newFaceVersion)
    : IM_NEW_FACE_VERSION;
  // 文本私信强制启用新版表情版本 (>= 1)，杜绝传 0/缺省导致服务端将小黄脸（黄豆）改写为小电视
  const faceVer: number = Math.floor(params.msgType) === IM_MSG_TYPE_TEXT
    ? (rawFaceVer > 0 ? rawFaceVer : IM_NEW_FACE_VERSION)
    : (rawFaceVer >= 0 ? rawFaceVer : IM_NEW_FACE_VERSION);
  const cleanDevId: string = params.devId.trim() !== '' ? params.devId.trim() : generateImDevId();

  // bilibili.im.type.Msg
  const msgBytes: number[] = [];
  appendVarintField(msgBytes, 1, BigInt(Math.floor(params.senderUid)));
  appendIntField(msgBytes, 2, receiverType);
  appendVarintField(msgBytes, 3, BigInt(Math.floor(params.receiverId)));
  appendIntField(msgBytes, 5, Math.floor(params.msgType));
  appendStringField(msgBytes, 6, cleanContent);
  appendVarintField(msgBytes, 8, BigInt(tsSec));
  if (faceVer > 0) {
    appendIntField(msgBytes, 16, faceVer);
  }

  // bilibili.im.interface.v1.ReqSendMsg
  const reqBytes: number[] = [];
  appendBytesField(reqBytes, 1, new Uint8Array(msgBytes));
  appendStringField(reqBytes, 5, cleanDevId);
  return new Uint8Array(reqBytes);
}

/** 规范化私信服务端返回的表情地址（补齐 https，保留原尺寸与动态路径） */
export function normalizeImEmoteUrl(raw: string): string {
  const s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.startsWith('//')) {
    return 'https:' + s;
  }
  if (s.startsWith('http://')) {
    return 'https://' + s.substring(7);
  }
  return s;
}

function decodeEmotionInfo(buf: Uint8Array, start: number, end: number): ImEmotionInfo | null {
  let text: string = '';
  let url: string = '';
  let size: number = 1;
  let gifUrl: string = '';
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        text = decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        url = normalizeImEmoteUrl(decodeUtf8Pure(buf, sl.start, sl.end));
      }
      pos = sl.nextPos;
    } else if (fnum === 3 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      const parsedSize: number = toSafeNumber(v.val);
      if (parsedSize > 0) {
        size = parsedSize;
      }
      pos = v.nextPos;
    } else if (fnum === 4 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        gifUrl = normalizeImEmoteUrl(decodeUtf8Pure(buf, sl.start, sl.end));
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  if (text === '' || !text.startsWith('[') || (url === '' && gifUrl === '')) {
    return null;
  }
  return {
    text: text,
    url: url,
    size: size,
    gifUrl: gifUrl
  };
}

/** 解码 `bilibili.im.interface.v1.RspSendMsg` Protobuf 字节流（含 field 2 `e_infos` 服务端权威表情表） */
export function decodeImSendMsgReply(buf: Uint8Array): ImSendMsgReplyDecoded {
  let msgKey: string = '';
  let msgContent: string = '';
  let seqno: string = '';
  const eInfos: ImEmotionInfo[] = [];
  let pos: number = 0;
  const end: number = buf.byteLength;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        msgKey = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        const em: ImEmotionInfo | null = decodeEmotionInfo(buf, sl.start, sl.end);
        if (em !== null) {
          eInfos.push(em);
        }
      }
      pos = sl.nextPos;
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        msgContent = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 6 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        seqno = v.val.toString();
      }
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return {
    msgKey: msgKey,
    msgContent: msgContent,
    seqno: seqno,
    eInfos: eInfos
  };
}

/** 解析私信 HTTP 接口（fetch_session_msgs / web_im/send_msg）返回的 `data.e_infos` 数组 */
export function parseWhisperEInfosJson(rawEInfos: Object | undefined | null): ImEmotionInfo[] {
  if (!Array.isArray(rawEInfos) || rawEInfos.length === 0) {
    return [];
  }
  const out: ImEmotionInfo[] = [];
  const seen: Set<string> = new Set<string>();
  const arr: Object[] = rawEInfos as Object[];
  for (let i = 0; i < arr.length; i++) {
    const entry: Record<string, Object> | null = asObj(arr[i]);
    if (entry === null) {
      continue;
    }
    const text: string = asStr(entry['text']).trim();
    if (text === '' || !text.startsWith('[') || seen.has(text)) {
      continue;
    }
    const rawPrimary: string = asStr(entry['url']).trim() !== ''
      ? asStr(entry['url'])
      : asStr(entry['uri']);
    const url: string = normalizeImEmoteUrl(rawPrimary);
    const gifUrl: string = normalizeImEmoteUrl(asStr(entry['gif_url']));
    if (url === '' && gifUrl === '') {
      continue;
    }
    const rawSize: number = Math.floor(asNum(entry['size'], 1));
    const size: number = rawSize > 0 ? rawSize : 1;
    seen.add(text);
    out.push({
      text: text,
      url: url,
      size: size,
      gifUrl: gifUrl
    });
  }
  return out;
}

/**
 * 将私信 `e_infos` 转换为全局表情注册表增量载荷：
 * - 优先静态 `url`（缺省回落 `gifUrl`），按 `size >= 2` 标记大表情；
 * - 跨家族防污染守卫：禁止非 `[tv_*]` 表情词条（如 `[doge]`/`[微笑]` 小黄脸）被已知小电视资源 URL 反向覆盖。
 */
export function buildSafeWhisperEmoteRegistration(
  eInfos: ImEmotionInfo[],
  tvUrlSet?: Set<string>
): WhisperEmoteRegPayload {
  const pairs: Record<string, string> = {};
  const largeTokens: string[] = [];
  const largeSeen: Set<string> = new Set<string>();
  for (let i = 0; i < eInfos.length; i++) {
    const item: ImEmotionInfo = eInfos[i];
    const token: string = item.text.trim();
    if (token === '' || !token.startsWith('[') || !token.endsWith(']')) {
      continue;
    }
    const chosenUrl: string = normalizeImEmoteUrl(item.url !== '' ? item.url : item.gifUrl);
    if (chosenUrl === '') {
      continue;
    }
    if (!token.startsWith('[tv_') && tvUrlSet !== undefined && tvUrlSet.has(chosenUrl)) {
      continue;
    }
    pairs[token] = chosenUrl;
    if (item.size >= 2 && !largeSeen.has(token)) {
      largeSeen.add(token);
      largeTokens.push(token);
    }
  }
  return {
    pairs: pairs,
    largeTokens: largeTokens
  };
}

/** 编码 `bilibili.im.interface.v1.ReqShareList` Protobuf 字节流（im.proto 上限为 20） */
export function encodeImShareListReq(size: number = 12, source: number = 0): Uint8Array {
  const cleanSize: number = Math.max(1, Math.min(20, Math.floor(Number.isFinite(size) ? size : 12)));
  const out: number[] = [];
  appendIntField(out, 1, cleanSize);
  if (Number.isFinite(source) && source > 0) {
    appendIntField(out, 2, Math.floor(source));
  }
  return new Uint8Array(out);
}

function decodeShareSessionInfo(buf: Uint8Array, start: number, end: number): ImShareSessionRaw | null {
  let talkerId: number = 0;
  let talkerUname: string = '';
  let talkerIcon: string = '';
  let officialType: number = -1;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      talkerId = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        talkerUname = decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
      pos = sl.nextPos;
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        talkerIcon = decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
      pos = sl.nextPos;
    } else if (fnum === 4 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      officialType = toSafeNumber(v.val);
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  if (talkerId <= 0) {
    return null;
  }
  return {
    talkerId: talkerId,
    talkerUname: talkerUname,
    talkerIcon: talkerIcon,
    officialType: officialType
  };
}

/** 解码 `bilibili.im.interface.v1.RspShareList` Protobuf 字节流 */
export function decodeImShareListReply(buf: Uint8Array): ImShareSessionRaw[] {
  const out: ImShareSessionRaw[] = [];
  let pos: number = 0;
  const end: number = buf.byteLength;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        const item: ImShareSessionRaw | null = decodeShareSessionInfo(buf, sl.start, sl.end);
        if (item !== null) {
          out.push(item);
        }
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return out;
}

/** 判定 talkerId 是否属于 B 站已知合成系统/小助手保留号段（如社区中心 844424930131966 等） */
export function isKnownSystemWhisperTalkerId(talkerId: number): boolean {
  if (!Number.isFinite(talkerId) || talkerId <= 0) {
    return false;
  }
  const id: number = Math.floor(talkerId);
  return id >= 844424930131900 && id <= 844424930132100;
}

/**
 * 判定 Web `get_sessions` 会话条目是否属于只读系统号：
 * - `system_msg_type > 0` 或命中已知系统保留号段必为系统号；
 * - 仅在 `account_info` 携带非空 `name` 或 `pic_url` 时才视作系统账号信息，
 *   避免服务端下发空对象 `account_info: {}` 时误伤全部普通私信好友。
 */
export function isWhisperSessionSystemAccount(
  talkerId: number,
  systemMsgType: number,
  accountInfoName: string,
  accountInfoPic: string
): boolean {
  if (Number.isFinite(systemMsgType) && Math.floor(systemMsgType) > 0) {
    return true;
  }
  if (isKnownSystemWhisperTalkerId(talkerId)) {
    return true;
  }
  return accountInfoName.trim() !== '' || accountInfoPic.trim() !== '';
}

/** 判断某条私信会话是否可作为视频转发接收方（过滤系统通知号、小助手、客服与本人） */
export function isShareableWhisperSession(item: WhisperSessionItem, myMid: number = 0): boolean {
  if (!Number.isFinite(item.talkerId) || item.talkerId <= 0) {
    return false;
  }
  if (myMid > 0 && Math.floor(item.talkerId) === Math.floor(myMid)) {
    return false;
  }
  if (isKnownSystemWhisperTalkerId(item.talkerId)) {
    return false;
  }
  if (item.isSystemAccount === true) {
    return false;
  }
  if ((item.systemMsgType ?? 0) > 0) {
    return false;
  }
  const sType: number = item.sessionType !== undefined && item.sessionType > 0 ? Math.floor(item.sessionType) : 1;
  if (sType !== 1 && sType !== 2) {
    return false;
  }
  return true;
}

/** 解析 `/x/relation/friends` 或 `/x/relation/followings` 返回的好友候选列表（兼容 data.list 或 data 数组） */
export function parseShareRelationCandidates(raw: Record<string, Object> | null): ImShareRelationCandidate[] {
  if (raw === null) {
    return [];
  }
  const rawData: Object | undefined = raw['data'];
  let list: Object[] | null = null;
  if (Array.isArray(rawData)) {
    list = rawData as Object[];
  } else {
    const dataObj: Record<string, Object> | null = asObj(rawData);
    if (dataObj !== null && Array.isArray(dataObj['list'])) {
      list = dataObj['list'] as Object[];
    }
  }
  if (list === null || list.length === 0) {
    return [];
  }
  const out: ImShareRelationCandidate[] = [];
  const seen: Set<number> = new Set<number>();
  for (let i = 0; i < list.length; i++) {
    const o: Record<string, Object> | null = asObj(list[i]);
    if (o === null) {
      continue;
    }
    const mid: number = Math.floor(asNum(o['mid'], 0));
    if (mid <= 0 || seen.has(mid)) {
      continue;
    }
    seen.add(mid);
    const uname: string = asStr(o['uname'] ?? o['name']).trim();
    const face: string = asStr(o['face'] ?? o['pic_url']).trim();
    out.push({
      mid: mid,
      uname: uname,
      face: face
    });
  }
  return out;
}

/**
 * 解析私信批量用户卡片接口响应（同时兼容两种官方结构）：
 * - `/x/polymer/pc-electron/v1/user/cards`：`data` 为 `{ [mid]: { name, face } }` 对象；
 * - `api.vc.bilibili.com/account/v1/user/cards`：`data` 为 `[{ mid, name, face }]` 数组。
 */
export function parseWhisperUserCardsMap(rawData: Object | undefined | null): Map<number, ImShareRelationCandidate> {
  const out: Map<number, ImShareRelationCandidate> = new Map<number, ImShareRelationCandidate>();
  if (rawData === undefined || rawData === null) {
    return out;
  }
  if (Array.isArray(rawData)) {
    const arr: Object[] = rawData as Object[];
    for (let i = 0; i < arr.length; i++) {
      const o: Record<string, Object> | null = asObj(arr[i]);
      if (o === null) {
        continue;
      }
      const mid: number = Math.floor(asNum(o['mid'], 0));
      if (mid <= 0) {
        continue;
      }
      out.set(mid, {
        mid: mid,
        uname: asStr(o['name'] ?? o['uname']).trim(),
        face: asStr(o['face'] ?? o['pic_url']).trim()
      });
    }
    return out;
  }
  const mapObj: Record<string, Object> | null = asObj(rawData);
  if (mapObj === null) {
    return out;
  }
  const keys: string[] = Object.keys(mapObj);
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const uo: Record<string, Object> | null = asObj(mapObj[k]);
    if (uo === null) {
      continue;
    }
    const midFromKey: number = Math.floor(asNum(k, 0));
    const midFromBody: number = Math.floor(asNum(uo['mid'], 0));
    const mid: number = midFromBody > 0 ? midFromBody : midFromKey;
    if (mid <= 0) {
      continue;
    }
    out.set(mid, {
      mid: mid,
      uname: asStr(uo['name'] ?? uo['uname']).trim(),
      face: asStr(uo['face'] ?? uo['pic_url']).trim()
    });
  }
  return out;
}

/**
 * 合并官方 gRPC ShareList、Web 最近私信好友、B 站互关好友与关注列表兜底：
 * - 优先级：gRPC ShareList（最近分享） -> Web 最近私信真人/群聊 -> `/x/relation/friends` 互关好友；
 * - 仅当上述三层均为空时，才按需回落至 `fallbackFollowings`（常访问关注），避免向已有真实好友列表混入无关大 UP 主；
 * - 全程过滤本人与系统通知号，按 talkerId + sessionType 去重并交叉补全缺失头像与昵称。
 */
export function mergeWhisperShareContacts(
  grpcItems: ImShareSessionRaw[],
  webSessions: WhisperSessionItem[],
  myMid: number = 0,
  limit: number = 12,
  mutualFriends?: ImShareRelationCandidate[],
  fallbackFollowings?: ImShareRelationCandidate[]
): WhisperSessionItem[] {
  const maxItems: number = Math.max(1, Math.floor(Number.isFinite(limit) ? limit : 12));
  const out: WhisperSessionItem[] = [];
  const indexByKey: Map<string, number> = new Map<string, number>();

  for (let i = 0; i < grpcItems.length; i++) {
    const g: ImShareSessionRaw = grpcItems[i];
    if (!Number.isFinite(g.talkerId) || g.talkerId <= 0) {
      continue;
    }
    const tid: number = Math.floor(g.talkerId);
    if ((myMid > 0 && tid === Math.floor(myMid)) || isKnownSystemWhisperTalkerId(tid)) {
      continue;
    }
    const key: string = String(tid) + '_1';
    if (indexByKey.has(key)) {
      continue;
    }
    if (out.length >= maxItems) {
      break;
    }
    indexByKey.set(key, out.length);
    out.push({
      talkerId: tid,
      sessionType: 1,
      uname: g.talkerUname !== '' ? g.talkerUname : ('用户 ' + String(tid)),
      face: normalizeShareAvatarUrl(g.talkerIcon),
      lastMsg: '',
      lastTimeSec: 0,
      unreadCount: 0,
      isSystemAccount: false
    });
  }

  for (let i = 0; i < webSessions.length; i++) {
    const w: WhisperSessionItem = webSessions[i];
    if (!isShareableWhisperSession(w, myMid)) {
      continue;
    }
    const sType: number = w.sessionType !== undefined && w.sessionType > 0 ? Math.floor(w.sessionType) : 1;
    const key: string = String(Math.floor(w.talkerId)) + '_' + String(sType);
    const existingIdx: number | undefined = indexByKey.get(key);
    if (existingIdx !== undefined) {
      const cur: WhisperSessionItem = out[existingIdx];
      if (cur.face === '' && w.face !== '') {
        cur.face = w.face;
      }
      if (cur.uname.startsWith('用户 ') && !w.uname.startsWith('用户 ')) {
        cur.uname = w.uname;
      }
      continue;
    }
    if (out.length >= maxItems) {
      continue;
    }
    indexByKey.set(key, out.length);
    out.push({
      talkerId: Math.floor(w.talkerId),
      sessionType: sType,
      uname: w.uname,
      face: w.face,
      lastMsg: w.lastMsg,
      lastTimeSec: w.lastTimeSec,
      unreadCount: w.unreadCount,
      topTs: w.topTs,
      maxSeqno: w.maxSeqno,
      isSystemAccount: false
    });
  }

  const appendRelationList = (candidates: ImShareRelationCandidate[] | undefined, allowAppend: boolean): void => {
    if (candidates === undefined || candidates.length === 0) {
      return;
    }
    for (let i = 0; i < candidates.length; i++) {
      const c: ImShareRelationCandidate = candidates[i];
      if (!Number.isFinite(c.mid) || c.mid <= 0) {
        continue;
      }
      const tid: number = Math.floor(c.mid);
      if ((myMid > 0 && tid === Math.floor(myMid)) || isKnownSystemWhisperTalkerId(tid)) {
        continue;
      }
      const normName: string = c.uname.trim();
      const normFace: string = normalizeShareAvatarUrl(c.face);
      const key: string = String(tid) + '_1';
      const existingIdx: number | undefined = indexByKey.get(key);
      if (existingIdx !== undefined) {
        const cur: WhisperSessionItem = out[existingIdx];
        if (cur.face === '' && normFace !== '') {
          cur.face = normFace;
        }
        if (cur.uname.startsWith('用户 ') && normName !== '') {
          cur.uname = normName;
        }
        continue;
      }
      if (!allowAppend || out.length >= maxItems) {
        continue;
      }
      indexByKey.set(key, out.length);
      out.push({
        talkerId: tid,
        sessionType: 1,
        uname: normName !== '' ? normName : ('用户 ' + String(tid)),
        face: normFace,
        lastMsg: '',
        lastTimeSec: 0,
        unreadCount: 0,
        isSystemAccount: false
      });
    }
  };

  appendRelationList(mutualFriends, true);
  if (out.length === 0) {
    appendRelationList(fallbackFollowings, true);
  }

  return out;
}

/** 判定 gRPC/业务返回码是否属于登录凭据失效（可触发一次 access_key 强制刷新重试） */
export interface WhisperShareMetaInput {
  hasDetail: boolean;
  switchedInPlace: boolean;
  detailIsBangumi: boolean;
  paramIsBangumi: boolean;
  currentAid: number;
  detailAid: number;
  paramAid: number;
  currentBvid: string;
  detailBvid: string;
  paramBvid: string;
  currentEpId: number;
  paramEpId: number;
  detailSeasonId: number;
  paramSeasonId: number;
  detailOwnerMid: number;
  paramOwnerMid: number;
}

export interface WhisperShareMetaResolved {
  isBangumi: boolean;
  aid: number;
  bvid: string;
  epId: number;
  seasonId: number;
  ownerMid: number;
}

export interface ImGrpcSendEvalResult {
  ok: boolean;
  code: number;
  grpcStatus: number;
  bizCode: number;
  message: string;
  msgKey: string;
  eInfos: ImEmotionInfo[];
  via: string;
  authFailed: boolean;
  confirmedWithoutTrailer: boolean;
}

/**
 * 统一解析播放页转发私信卡片元数据：
 * - 严格区分 UGC 合集（`detail.seasonId > 0` 但 `detail.isBangumi !== true`）与番剧，严禁把合集视频误判为番剧；
 * - 仅在冷启动尚未拿到 `detail` 且未页内切集时，回退 `param.isBangumi` / `param.epId` / `param.bvid` / `param.aid`。
 */
export function resolveWhisperShareCardMeta(input: WhisperShareMetaInput): WhisperShareMetaResolved {
  const allowParamFallback: boolean = !input.hasDetail && !input.switchedInPlace;
  const isBangumiFlag: boolean = input.hasDetail
    ? input.detailIsBangumi
    : (allowParamFallback && input.paramIsBangumi);
  const seasonId: number = isBangumiFlag
    ? (input.detailSeasonId > 0
      ? Math.floor(input.detailSeasonId)
      : (allowParamFallback && input.paramSeasonId > 0 ? Math.floor(input.paramSeasonId) : 0))
    : 0;
  const epId: number = isBangumiFlag
    ? (input.currentEpId > 0
      ? Math.floor(input.currentEpId)
      : (allowParamFallback && input.paramEpId > 0 ? Math.floor(input.paramEpId) : 0))
    : 0;
  const isBangumi: boolean = isBangumiFlag && (epId > 0 || seasonId > 0);
  const bvid: string = input.currentBvid.trim() !== ''
    ? input.currentBvid.trim()
    : (input.detailBvid.trim() !== '' ? input.detailBvid.trim() : (allowParamFallback ? input.paramBvid.trim() : ''));
  const rawAid: number = input.currentAid > 0
    ? Math.floor(input.currentAid)
    : (input.detailAid > 0
      ? Math.floor(input.detailAid)
      : (allowParamFallback && input.paramAid > 0 ? Math.floor(input.paramAid) : 0));
  const aid: number = rawAid > 0 ? rawAid : (bvid !== '' ? bvToAv(bvid) : 0);
  const ownerMid: number = input.detailOwnerMid > 0
    ? Math.floor(input.detailOwnerMid)
    : (allowParamFallback && input.paramOwnerMid > 0 ? Math.floor(input.paramOwnerMid) : 0);
  return {
    isBangumi: isBangumi,
    aid: aid,
    bvid: bvid,
    epId: epId,
    seasonId: seasonId,
    ownerMid: ownerMid
  };
}

/** 判定响应头是否声明 gRPC 协议内容类型（兼容大小写与 charset/proto 后缀） */
export function isGrpcContentType(headers: Record<string, string>): boolean {
  const keys: string[] = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === 'content-type') {
      const val: string = (headers[keys[i]] ?? '').toLowerCase();
      if (val.indexOf('application/grpc') >= 0) {
        return true;
      }
    }
  }
  return false;
}

function getHeaderCaseInsensitive(headers: Record<string, string>, targetLower: string): string {
  const keys: string[] = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === targetLower) {
      return (headers[keys[i]] ?? '').trim();
    }
  }
  return '';
}

/**
 * 判定 IM gRPC 响应是否被边缘网关/WAF 拦截而从未抵达真实 IM 业务服务：
 * - 典型特征：携带 `x-sec-request-id` 或 `grpc-message` 含 `banned`/`blocked`/`forbidden`（且缺少 `bili-status-code` 与 `grpc-status-details-bin`）；
 * - 或边缘返回 gRPC `12 (UNIMPLEMENTED)` / `14 (UNAVAILABLE)` 且无业务状态头；
 * - 此类请求在网关边缘即被拒绝，允许安全故障转移到备用 gRPC 域名，不会导致写接口重复投递。
 */
export function isImGrpcGatewayBlocked(headers: Record<string, string>): boolean {
  const rawStatus: string = getHeaderCaseInsensitive(headers, 'grpc-status');
  const grpcStatus: number = rawStatus !== '' && /^-?\d+$/.test(rawStatus) ? Number(rawStatus) : -1;
  if (grpcStatus <= 0) {
    return false;
  }
  const biliStatus: string = getHeaderCaseInsensitive(headers, 'bili-status-code');
  const detailsBin: string = getHeaderCaseInsensitive(headers, 'grpc-status-details-bin');
  if (biliStatus !== '' || detailsBin !== '') {
    return false;
  }
  const secReqId: string = getHeaderCaseInsensitive(headers, 'x-sec-request-id');
  if (secReqId !== '') {
    return true;
  }
  const lowMsg: string = getHeaderCaseInsensitive(headers, 'grpc-message').toLowerCase();
  if (lowMsg.indexOf('banned') >= 0 || lowMsg.indexOf('blocked') >= 0 || lowMsg.indexOf('forbidden') >= 0) {
    return true;
  }
  return grpcStatus === 12 || grpcStatus === 14;
}

/**
 * 判定 IM gRPC 响应是否已到达真实业务端点（用于终止多域名故障切换）：
 * - 带有有效 `grpc-status` (>= 0) 且非边缘网关 WAF 拦截时终止；
 * - 若被边缘 WAF 拒绝（如 OpenResty 返回 `grpc-status: 9 / request was banned / x-sec-request-id`），返回 `false` 以继续切换备域名；
 * - 若运营商代理/HTTP 栈丢弃了 HTTP/2 trailer，但已收到 HTTP 200 + `application/grpc` + 完整 5 字节 gRPC 帧，
 *   同样视为已抵达服务端，严禁对写接口 `SendMsg` 盲目重放到备域名导致重复发送或误报网络失败。
 */
export function isImGrpcResponseTerminal(
  resOk: boolean,
  headers: Record<string, string>,
  body: ArrayBuffer | Uint8Array | null
): boolean {
  const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(headers);
  if (st.grpcStatus >= 0) {
    if (isImGrpcGatewayBlocked(headers)) {
      return false;
    }
    return true;
  }
  if (!resOk || body === null || !isGrpcContentType(headers)) {
    return false;
  }
  const unframed: GrpcUnframeResult = unframeGrpcPayload(body);
  return unframed.ok && unframed.payload !== null;
}

/** 判定 `ImInterface/ShareList` 响应是否可安全解码（兼容缺失 HTTP/2 trailer 的完整 gRPC 200 响应） */
export function canDecodeImShareListResponse(
  resOk: boolean,
  headers: Record<string, string>,
  body: ArrayBuffer | Uint8Array | null
): boolean {
  if (!resOk || body === null) {
    return false;
  }
  const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(headers);
  if (st.grpcStatus > 0) {
    return false;
  }
  if (st.grpcStatus === 0) {
    return true;
  }
  if (!isGrpcContentType(headers)) {
    return false;
  }
  const unframed: GrpcUnframeResult = unframeGrpcPayload(body);
  return unframed.ok && unframed.payload !== null;
}

/**
 * 统一裁决 `ImInterface/SendMsg` gRPC 响应结果：
 * - `grpc-status=0` + HTTP 2xx：明确成功，解包 `msg_key` 与 `e_infos`；
 * - `grpc-status > 0`：明确业务/鉴权拒绝，保留 `grpcStatus`（含 16 UNAUTHENTICATED）触发一次凭据强制刷新重试；
 * - `grpc-status` 缺失（HTTP/2 trailer 被丢弃）但 HTTP 2xx + `application/grpc` + 帧内解出服务端真实 64 位 `msg_key`：
 *   确认投递成功，彻底消除真发成功却向用户报“网络异常”的误判。
 */
export function evaluateImGrpcSendResponse(
  resOk: boolean,
  statusCode: number,
  headers: Record<string, string>,
  body: ArrayBuffer | Uint8Array | null
): ImGrpcSendEvalResult {
  const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(headers);
  if (st.grpcStatus === 0 && resOk) {
    let msgKey: string = '';
    let eInfos: ImEmotionInfo[] = [];
    if (body !== null) {
      const unframed: GrpcUnframeResult = unframeGrpcPayload(body);
      if (unframed.ok && unframed.payload !== null) {
        const decoded: ImSendMsgReplyDecoded = decodeImSendMsgReply(unframed.payload);
        msgKey = decoded.msgKey;
        eInfos = decoded.eInfos;
      }
    }
    return {
      ok: true,
      code: 0,
      grpcStatus: 0,
      bizCode: 0,
      message: '',
      msgKey: msgKey,
      eInfos: eInfos,
      via: 'grpc',
      authFailed: false,
      confirmedWithoutTrailer: false
    };
  }
  if (st.grpcStatus > 0) {
    const resolvedCode: number = st.bizCode !== 0 ? st.bizCode : st.grpcStatus;
    return {
      ok: false,
      code: resolvedCode,
      grpcStatus: st.grpcStatus,
      bizCode: st.bizCode,
      message: formatImSendErrorMessage(resolvedCode, st.message),
      msgKey: '',
      eInfos: [],
      via: 'grpc',
      authFailed: isImAuthFailureCode(resolvedCode, st.grpcStatus),
      confirmedWithoutTrailer: false
    };
  }
  if (resOk && isGrpcContentType(headers) && body !== null) {
    const unframed: GrpcUnframeResult = unframeGrpcPayload(body);
    if (unframed.ok && unframed.payload !== null) {
      const decoded: ImSendMsgReplyDecoded = decodeImSendMsgReply(unframed.payload);
      if (decoded.msgKey !== '') {
        return {
          ok: true,
          code: 0,
          grpcStatus: -1,
          bizCode: 0,
          message: '',
          msgKey: decoded.msgKey,
          eInfos: decoded.eInfos,
          via: 'grpc_body',
          authFailed: false,
          confirmedWithoutTrailer: true
        };
      }
    }
  }
  return {
    ok: false,
    code: statusCode > 0 ? -statusCode : -1,
    grpcStatus: st.grpcStatus,
    bizCode: st.bizCode,
    message: '网络异常，私信服务暂不可达，请稍后重试',
    msgKey: '',
    eInfos: [],
    via: 'grpc_transport',
    authFailed: false,
    confirmedWithoutTrailer: false
  };
}

export function isImAuthFailureCode(code: number, grpcStatus: number = -1): boolean {
  return code === -101 || code === -2 || code === -663 || code === 16 || grpcStatus === 16;
}

/** 判定业务错误码是否为服务端明确拒绝（严禁跨通道盲目重发导致重复发送或遮盖真实原因） */
export function isImBusinessRejectCode(code: number): boolean {
  return code === -101 ||
    code === -111 ||
    code === 21007 ||
    code === 21015 ||
    code === 21020 ||
    code === 21026 ||
    code === 21028 ||
    code === 21035 ||
    code === 21037 ||
    code === 21041 ||
    code === 21042 ||
    code === 21046 ||
    code === 21047 ||
    code === 25003 ||
    code === 25005 ||
    code === 700013 ||
    code === 700014;
}

/** 将 B 站私信 gRPC / Web 错误码转换为清晰可读的中文用户提示 */
export function formatImSendErrorMessage(code: number, rawMessage: string = ''): string {
  const cleanRaw: string = rawMessage.trim();
  const hasReadableServerText: boolean = cleanRaw !== '' &&
    cleanRaw !== '0' &&
    !/^-?\d+$/.test(cleanRaw) &&
    cleanRaw.toUpperCase() !== 'UNKNOWN' &&
    /[\u4e00-\u9fff]/.test(cleanRaw);

  if (code === -101) {
    return '登录状态已失效，请重新登录 B 站账号';
  }
  if (code === -663) {
    return 'App 鉴权校验失败，请重新登录后重试';
  }
  if (code === 16) {
    return 'App 鉴权已失效，请重新登录后重试';
  }
  if (code === -111) {
    return '登录校验失效，请重新登录后重试';
  }
  if (code === -352 || code === -403 || (code === 9 && cleanRaw.toLowerCase().indexOf('banned') >= 0)) {
    return '触发风控校验，请稍后重试';
  }
  if (code === 21007) {
    return '消息内容过长，请精简后重试';
  }
  if (code === 21015) {
    return '需绑定手机号后才可发送私信';
  }
  if (code === 21020) {
    return '发送消息过于频繁，请稍后再试';
  }
  if (code === 21026) {
    return '不能给自己发送私信';
  }
  if (code === 21028) {
    return 'B 站私信服务升级中，暂无法发送';
  }
  if (code === 21035) {
    return '当前通道暂不支持发送该类消息';
  }
  if (code === 21037) {
    return '消息内容格式校验未通过，请稍后重试';
  }
  if (code === 21041) {
    return '消息已超过 2 分钟撤回时限';
  }
  if (code === 21042) {
    return '该条消息已经撤回';
  }
  if (code === 21046) {
    return '发送消息频率过高，请 24 小时后再试';
  }
  if (code === 21047) {
    return '对方主动回复或关注你前，最多发送 1 条消息';
  }
  if (code === 25003) {
    return '因对方隐私设置，暂无法发送私信';
  }
  if (code === 25005) {
    return '你已拉黑对方，请先移出黑名单后再发送';
  }
  if (code === 700013 || code === 700014) {
    return '该群聊已解散或你已不在该群聊中';
  }
  if (hasReadableServerText) {
    return cleanRaw;
  }
  if (code === -400) {
    return '私信参数异常，请刷新后重试';
  }
  return code !== 0 ? ('私信发送失败（错误码 ' + String(code) + '）') : '私信发送失败，请稍后重试';
}
