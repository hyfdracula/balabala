import { BangumiCardItem, SearchUpItem, VideoCardItem } from '../../common/Types';
import { avToBv } from '../net/Md5';
import {
  appendBytesField,
  appendIntField,
  appendStringField,
  ByteSliceResult,
  decodeUtf8Pure,
  readLengthDelimited,
  readVarint,
  skipWireField,
  toSafeNumber,
  VarintReadResult
} from './BiliReplyGrpcCodec';

/**
 * 零依赖纯 ArkTS B 站搜索 gRPC 线协议编解码与结果规范化引擎：
 * - 零 HarmonyOS SDK 导入，可在 HarmonyOS 运行期与 Node 单元测试中完全一致执行；
 * - 覆盖 `bilibili.polymer.app.search.v1.Search/SearchAll`（官方移动端主搜索通道），支持自动纠错词
 *   （`SearchNoResultSuggestWordCard`）、官方置顶 UP 卡（`SearchAuthorNewCard`）、番剧影视卡（`SearchBangumiCard`）、
 *   视频卡（`SearchVideoCard`）及游标分页（`Pagination` / `PaginationReply`），自动过滤广告/课堂/动态杂项；
 * - 同步提供 Web `search/type` 非视频脏条目（如 `type: 'ketang'` 付费课程误转假 BV 号）守卫、时长解析与跨页去重合并。
 */

export const BILI_GRPC_SEARCH_ALL: string = '/bilibili.polymer.app.search.v1.Search/SearchAll';

export const GRPC_SEARCH_ORDER_DEFAULT: number = 0;
export const GRPC_SEARCH_ORDER_CLICK: number = 1;
export const GRPC_SEARCH_ORDER_PUBDATE: number = 2;
export const GRPC_SEARCH_ORDER_DANMAKU: number = 3;

export interface SearchAllGrpcReqParams {
  keyword: string;
  order?: number;
  tidList?: string;
  durationList?: string;
  fromSource?: string;
  isOrgQuery?: boolean;
  pageSize?: number;
  nextCursor?: string;
}

export interface GrpcSearchVideoRaw {
  aid: number;
  bvid: string;
  cid: number;
  title: string;
  cover: string;
  author: string;
  mid: number;
  face: string;
  play: number;
  viewContent: string;
  danmaku: number;
  durationText: string;
  ptime: number;
  badgeText: string;
  isChargeOnly: boolean;
  width?: number;
  height?: number;
  trackId: string;
}

export interface GrpcSearchAuthorRaw {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  fans: number;
  archives: number;
  level: number;
  isUp: boolean;
  roomId: number;
  isLive: boolean;
  officialVerifyType: number;
  officialVerifyDesc: string;
}

export interface GrpcSearchBangumiRaw {
  seasonId: number;
  epId: number;
  title: string;
  cover: string;
  score: string;
  indexShow: string;
  seasonTypeName: string;
  desc: string;
}

export interface SearchAllGrpcDecoded {
  keyword: string;
  trackId: string;
  nextCursor: string;
  correctedKeyword: string;
  correctionTitle: string;
  videos: GrpcSearchVideoRaw[];
  authors: GrpcSearchAuthorRaw[];
  bangumis: GrpcSearchBangumiRaw[];
}

interface OfficialVerifyDecoded {
  type: number;
  desc: string;
}

interface ShareVideoDecoded {
  bvid: string;
  cid: number;
}

interface UriVideoMetaDecoded {
  cid: number;
  width?: number;
  height?: number;
}

interface SuggestCardDecoded {
  title: string;
  content: string;
}

function toSignedInt32(u: bigint): number {
  const low32: bigint = u & 0xffffffffn;
  if (low32 >= 0x80000000n) {
    return Number(low32 - 0x100000000n);
  }
  return Number(low32);
}

function readLittleEndianFloat64(buf: Uint8Array, pos: number, limit: number): number {
  if (pos + 8 > limit) {
    return 0;
  }
  const view: DataView = new DataView(buf.buffer, buf.byteOffset + pos, 8);
  const val: number = view.getFloat64(0, true);
  return Number.isFinite(val) ? val : 0;
}

function stripBasicHtml(raw: string): string {
  if (raw === '') {
    return '';
  }
  return raw
    .replace(/<[^>]+>/g, '')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .trim();
}

function normalizeSearchKeyCompare(raw: string): string {
  return stripBasicHtml(raw).replace(/\s+/g, ' ').trim().toLowerCase();
}

/** 将搜索页 Web 排序 ID 映射为 gRPC `SearchAllRequest.order` 枚举；不支持的 `stow` 返回 `-1` 交由 App REST / Web 通道处理 */
export function mapWebOrderToGrpcSearchOrder(order: string): number {
  const clean: string = order.trim().toLowerCase();
  if (clean === '' || clean === 'totalrank' || clean === 'default') {
    return GRPC_SEARCH_ORDER_DEFAULT;
  }
  if (clean === 'click' || clean === 'view') {
    return GRPC_SEARCH_ORDER_CLICK;
  }
  if (clean === 'pubdate') {
    return GRPC_SEARCH_ORDER_PUBDATE;
  }
  if (clean === 'dm' || clean === 'danmaku') {
    return GRPC_SEARCH_ORDER_DANMAKU;
  }
  return -1;
}

/** 将搜索页时长档位 `0..4` 映射为 gRPC/App 的 `duration_list` 字符串 */
export function mapDurationToGrpcDurationList(duration: number): string {
  const d: number = Math.floor(duration);
  if (d >= 1 && d <= 4) {
    return String(d);
  }
  return '';
}

/**
 * 解析搜索结果时长文案（兼容 `8:52`、`2:38:05`、`共5集 3:26:07`、`共2集 43:59` 及纯秒数）。
 */
export function parseSearchDurationText(raw: string): number {
  const clean: string = raw.trim();
  if (clean === '') {
    return 0;
  }
  const clockMatch: RegExpMatchArray | null = clean.match(/(\d+):(\d{1,2})(?::(\d{1,2}))?/);
  if (clockMatch !== null) {
    const a: number = Number(clockMatch[1]);
    const b: number = Number(clockMatch[2]);
    const hasThird: boolean = clockMatch[3] !== undefined && clockMatch[3] !== '';
    if (hasThird) {
      const c: number = Number(clockMatch[3]);
      if (Number.isFinite(a) && Number.isFinite(b) && Number.isFinite(c)) {
        return Math.max(0, Math.floor(a * 3600 + b * 60 + c));
      }
    } else if (Number.isFinite(a) && Number.isFinite(b)) {
      return Math.max(0, Math.floor(a * 60 + b));
    }
  }
  const num: number = Number(clean);
  return Number.isFinite(num) && num > 0 ? Math.floor(num) : 0;
}

/** 从纠错提示文案（如 `已匹配"滔搏电子竞技俱乐部"的搜索结果`）提取纠错后的关键词 */
export function extractCorrectedKeywordFromSuggest(content: string, title: string, origKeyword: string): string {
  let candidate: string = stripBasicHtml(content);
  if (candidate === '' && title !== '') {
    const cleanTitle: string = stripBasicHtml(title);
    const quoted: RegExpMatchArray | null =
      cleanTitle.match(/[\u201C"\u300C]([^\u201D"\u300D]{1,80})[\u201D"\u300D]/);
    if (quoted !== null && quoted.length > 1) {
      candidate = quoted[1].trim();
    }
  }
  if (candidate === '') {
    return '';
  }
  if (normalizeSearchKeyCompare(candidate) === normalizeSearchKeyCompare(origKeyword)) {
    return '';
  }
  return candidate;
}

/**
 * 守卫 Web `/x/web-interface/wbi/search/type?search_type=video` 响应条目：
 * - B 站 Web 视频搜索会混入 `type: "ketang"`（付费课堂课程，无 `bvid`，`id` 为课程季 ID）；
 * - 若直接交给 `parseStandardVideo` 会将课程 ID 误当 `aid` 并转出不存在的假 `BV` 号卡片，此处显式拦截。
 */
export function isValidWebSearchVideoRaw(raw: Record<string, Object>): boolean {
  const typeVal: Object | undefined = raw['type'];
  if (typeof typeVal === 'string') {
    const t: string = typeVal.trim().toLowerCase();
    if (t !== '' && t !== 'video') {
      return false;
    }
  }
  const bvidVal: Object | undefined = raw['bvid'];
  const bvid: string = typeof bvidVal === 'string' ? bvidVal.trim() : '';
  if (bvid !== '') {
    return true;
  }
  const aidVal: Object | undefined = raw['aid'];
  if (typeof aidVal === 'number' && Number.isFinite(aidVal) && aidVal > 0) {
    return true;
  }
  if (typeof aidVal === 'string') {
    const n: number = Number(aidVal.trim());
    if (Number.isFinite(n) && n > 0) {
      return true;
    }
  }
  return false;
}

/** 构造用于跨页去重的规范视频键（优先规范化 BV 号，其次正数 aid，最后 id） */
function canonicalSearchVideoKey(item: VideoCardItem): string {
  const bv: string = item.bvid.trim();
  if (bv !== '') {
    return bv.startsWith('bv') || bv.startsWith('BV') ? ('BV' + bv.substring(2)) : bv;
  }
  if (item.aid > 0) {
    return 'av_' + String(Math.floor(item.aid));
  }
  return item.id.trim();
}

/** 跨页追加搜索视频并按规范视频键去重，避免游标/分页边界重复卡片引发重复 key */
export function mergeUniqueSearchVideos(
  existing: VideoCardItem[],
  incoming: VideoCardItem[]
): VideoCardItem[] {
  if (incoming.length === 0) {
    return existing.slice();
  }
  const out: VideoCardItem[] = existing.slice();
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    const k: string = canonicalSearchVideoKey(existing[i]);
    if (k !== '') {
      seen.add(k);
    }
  }
  for (let i = 0; i < incoming.length; i++) {
    const item: VideoCardItem = incoming[i];
    const k: string = canonicalSearchVideoKey(item);
    if (k !== '' && seen.has(k)) {
      continue;
    }
    if (k !== '') {
      seen.add(k);
    }
    out.push(item);
  }
  return out;
}

/**
 * 将 gRPC/App 综合搜索返回的权威置顶 UP（`author_new`）前置合并到 `bili_user` 列表：
 * - 按 `mid` 去重，若两端都命中同一 UP，补齐缺失的认证描述/直播间/粉丝数等字段；
 * - 保障输入错别字（如「滔博电子竞技俱乐部」）时官方号不被假冒小号淹没。
 */
export function mergeGrpcAuthorsIntoUps(
  grpcAuthors: SearchUpItem[],
  webUps: SearchUpItem[]
): SearchUpItem[] {
  if (grpcAuthors.length === 0) {
    return webUps.slice();
  }
  const webByMid: Map<number, SearchUpItem> = new Map<number, SearchUpItem>();
  for (let i = 0; i < webUps.length; i++) {
    const u: SearchUpItem = webUps[i];
    if (u.mid > 0 && !webByMid.has(u.mid)) {
      webByMid.set(u.mid, u);
    }
  }
  const out: SearchUpItem[] = [];
  const seen: Set<number> = new Set<number>();
  for (let i = 0; i < grpcAuthors.length; i++) {
    const g: SearchUpItem = grpcAuthors[i];
    if (g.mid <= 0 || seen.has(g.mid)) {
      continue;
    }
    seen.add(g.mid);
    const w: SearchUpItem | undefined = webByMid.get(g.mid);
    if (w !== undefined) {
      const effVerifyType: number =
        (g.officialVerifyType !== undefined && g.officialVerifyType >= 0)
          ? g.officialVerifyType
          : (w.officialVerifyType ?? -1);
      const effVerifyDesc: string =
        (g.officialVerifyDesc ?? '') !== '' ? (g.officialVerifyDesc ?? '') : (w.officialVerifyDesc ?? '');
      const effRoomId: number = (g.roomId ?? 0) > 0 ? (g.roomId ?? 0) : (w.roomId ?? 0);
      out.push({
        mid: g.mid,
        uname: g.uname !== '' ? g.uname : w.uname,
        face: g.face !== '' ? g.face : w.face,
        sign: g.sign !== '' ? g.sign : w.sign,
        fans: g.fans > 0 ? g.fans : w.fans,
        videos: g.videos > 0 ? g.videos : w.videos,
        officialVerify: effVerifyType >= 0 ? effVerifyType : undefined,
        officialDesc: effVerifyDesc !== '' ? effVerifyDesc : undefined,
        officialVerifyType: effVerifyType,
        officialVerifyDesc: effVerifyDesc,
        isLive: g.isLive === true || w.isLive === true,
        roomId: effRoomId,
        level: (g.level ?? 0) > 0 ? g.level : w.level,
        isUpuser: g.isUpuser === true || w.isUpuser === true
      });
    } else {
      out.push(g);
    }
  }
  for (let i = 0; i < webUps.length; i++) {
    const w: SearchUpItem = webUps[i];
    if (w.mid > 0 && !seen.has(w.mid)) {
      seen.add(w.mid);
      out.push(w);
    }
  }
  return out;
}

/** 按 `seasonId` 去重合并 gRPC 番剧卡与 Web 番剧/影视结果 */
export function mergeUniqueSearchBangumis(
  primary: BangumiCardItem[],
  secondary: BangumiCardItem[]
): BangumiCardItem[] {
  const out: BangumiCardItem[] = [];
  const seen: Set<number> = new Set<number>();
  const lists: BangumiCardItem[][] = [primary, secondary];
  for (let li = 0; li < lists.length; li++) {
    const arr: BangumiCardItem[] = lists[li];
    for (let i = 0; i < arr.length; i++) {
      const b: BangumiCardItem = arr[i];
      if (b.seasonId <= 0 || seen.has(b.seasonId)) {
        continue;
      }
      seen.add(b.seasonId);
      out.push(b);
    }
  }
  return out;
}

/** 编码 `bilibili.polymer.app.search.v1.SearchAllRequest` */
export function encodeSearchAllReq(params: SearchAllGrpcReqParams): Uint8Array {
  const out: number[] = [];
  const kw: string = params.keyword.trim();
  if (kw !== '') {
    appendStringField(out, 1, kw);
  }
  const order: number = params.order !== undefined ? Math.floor(params.order) : 0;
  if (order > 0) {
    appendIntField(out, 2, order);
  }
  const tidList: string = (params.tidList ?? '').trim();
  if (tidList !== '') {
    appendStringField(out, 3, tidList);
  }
  const durList: string = (params.durationList ?? '').trim();
  if (durList !== '') {
    appendStringField(out, 4, durList);
  }
  const fromSrc: string = (params.fromSource ?? '').trim();
  if (fromSrc !== '') {
    appendStringField(out, 6, fromSrc);
  }
  if (params.isOrgQuery === true) {
    appendIntField(out, 7, 1);
  }
  const pageSize: number = params.pageSize !== undefined ? Math.floor(params.pageSize) : 0;
  const nextCursor: string = (params.nextCursor ?? '').trim();
  if (pageSize > 0 || nextCursor !== '') {
    const pag: number[] = [];
    if (pageSize > 0) {
      appendIntField(pag, 1, pageSize);
    }
    if (nextCursor !== '') {
      appendStringField(pag, 2, nextCursor);
    }
    appendBytesField(out, 10, new Uint8Array(pag));
  }
  return new Uint8Array(out);
}

function decodePaginationReplyNext(buf: Uint8Array, start: number, end: number): string {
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
      pos = sl.nextPos;
      if (sl.ok) {
        return decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return '';
}

function decodeReasonStyleText(buf: Uint8Array, start: number, end: number): string {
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
      pos = sl.nextPos;
      if (sl.ok) {
        return decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return '';
}

function decodeOfficialVerify(buf: Uint8Array, start: number, end: number): OfficialVerifyDecoded {
  let hasExplicitType: boolean = false;
  let typeVal: number = -1;
  let desc: string = '';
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
      hasExplicitType = true;
      typeVal = toSignedInt32(v.val);
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        desc = decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  // proto3 中个人认证 type=0 会被省略，仅凭非空 desc 判定个人认证；空子消息或负值按未认证(-1)处理
  if (!hasExplicitType) {
    typeVal = desc !== '' ? 0 : -1;
  } else if (typeVal !== 0 && typeVal !== 1) {
    typeVal = -1;
  }
  return { type: typeVal, desc: desc };
}

function decodeShareVideo(buf: Uint8Array, start: number, end: number): ShareVideoDecoded {
  let bvid: string = '';
  let cid: number = 0;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let vp: number = sl.start;
        while (vp < sl.end) {
          const vTag: VarintReadResult = readVarint(buf, vp, sl.end);
          if (!vTag.ok) {
            break;
          }
          vp = vTag.nextPos;
          const vf: number = Number(vTag.val >> 3n);
          const vw: number = Number(vTag.val & 7n);
          if (vf === 1 && vw === 2) {
            const bSl: ByteSliceResult = readLengthDelimited(buf, vp, sl.end);
            vp = bSl.nextPos;
            if (bSl.ok) {
              bvid = decodeUtf8Pure(buf, bSl.start, bSl.end).trim();
            }
          } else if (vf === 2 && vw === 0) {
            const cVal: VarintReadResult = readVarint(buf, vp, sl.end);
            cid = Math.max(0, toSafeNumber(cVal.val));
            vp = cVal.nextPos;
          } else {
            vp = skipWireField(buf, vp, vw, sl.end);
          }
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return { bvid: bvid, cid: cid };
}

function decodeUriVideoMeta(uri: string): UriVideoMetaDecoded {
  let cid: number = 0;
  let width: number | undefined = undefined;
  let height: number | undefined = undefined;
  if (uri === '') {
    return { cid: 0 };
  }
  const cm: RegExpMatchArray | null = uri.match(/[?&]cid=(\d+)/);
  if (cm !== null && cm.length > 1) {
    const c: number = Number(cm[1]);
    if (Number.isFinite(c) && c > 0) {
      cid = Math.floor(c);
    }
  }
  const wm: RegExpMatchArray | null = uri.match(/[?&]player_width=(\d+)/);
  const hm: RegExpMatchArray | null = uri.match(/[?&]player_height=(\d+)/);
  if (wm !== null && hm !== null && wm.length > 1 && hm.length > 1) {
    const rw: number = Number(wm[1]);
    const rh: number = Number(hm[1]);
    const rm: RegExpMatchArray | null = uri.match(/[?&]player_rotate=(\d+)/);
    const rot: number = rm !== null && rm.length > 1 ? Number(rm[1]) : 0;
    if (Number.isFinite(rw) && Number.isFinite(rh) && rw > 0 && rh > 0) {
      const swap: boolean = rot === 1 || rot === 90 || rot === 270;
      width = swap ? rh : rw;
      height = swap ? rw : rh;
    }
  }
  return { cid: cid, width: width, height: height };
}

function decodeSuggestKeywordCard(buf: Uint8Array, start: number, end: number): SuggestCardDecoded {
  let title: string = '';
  let content: string = '';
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
      pos = sl.nextPos;
      if (sl.ok) {
        title = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 6 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        content = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return { title: title, content: content };
}

function decodeSearchVideoCard(
  buf: Uint8Array,
  start: number,
  end: number,
  paramStr: string,
  uri: string,
  itemTrackId: string
): GrpcSearchVideoRaw | null {
  let title: string = '';
  let cover: string = '';
  let bvid: string = '';
  let cid: number = 0;
  let play: number = 0;
  let viewContent: string = '';
  let danmaku: number = 0;
  let author: string = '';
  let mid: number = 0;
  let face: string = '';
  let durationText: string = '';
  let ptime: number = 0;
  let badgeText: string = '';
  let isChargeOnly: boolean = false;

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
      pos = sl.nextPos;
      if (sl.ok) {
        title = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        cover = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 6 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const sv: ShareVideoDecoded = decodeShareVideo(buf, sl.start, sl.end);
        if (sv.bvid !== '') {
          bvid = sv.bvid;
        }
        if (sv.cid > 0) {
          cid = sv.cid;
        }
      }
    } else if (fnum === 8 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      play = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 9 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      danmaku = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 10 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        author = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 12 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        durationText = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if ((fnum === 13 || fnum === 19 || fnum === 31) && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const txt: string = decodeReasonStyleText(buf, sl.start, sl.end);
        if (txt !== '') {
          if (txt.indexOf('充电') >= 0) {
            isChargeOnly = true;
          }
          if (badgeText === '') {
            badgeText = txt;
          }
        }
      }
    } else if (fnum === 14 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      mid = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 22 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        face = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 23 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      ptime = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 24 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        viewContent = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 27 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok && sl.end > sl.start) {
        isChargeOnly = true;
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  const parsedAid: number = /^\d+$/.test(paramStr.trim()) ? Number(paramStr.trim()) : 0;
  const aid: number = Number.isFinite(parsedAid) && parsedAid > 0 ? Math.floor(parsedAid) : 0;
  if (bvid === '' && aid > 0) {
    bvid = avToBv(aid);
  }
  if (bvid === '' && aid <= 0) {
    return null;
  }
  const uriMeta: UriVideoMetaDecoded = decodeUriVideoMeta(uri);
  if (cid <= 0 && uriMeta.cid > 0) {
    cid = uriMeta.cid;
  }
  return {
    aid: aid,
    bvid: bvid,
    cid: cid,
    title: title,
    cover: cover,
    author: author,
    mid: mid,
    face: face,
    play: play,
    viewContent: viewContent,
    danmaku: danmaku,
    durationText: durationText,
    ptime: ptime,
    badgeText: badgeText,
    isChargeOnly: isChargeOnly,
    width: uriMeta.width,
    height: uriMeta.height,
    trackId: itemTrackId
  };
}

function decodeSearchAuthorCard(
  buf: Uint8Array,
  start: number,
  end: number,
  paramStr: string,
  isNewCard: boolean
): GrpcSearchAuthorRaw | null {
  let uname: string = '';
  let face: string = '';
  let sign: string = '';
  let fans: number = 0;
  let archives: number = 0;
  let level: number = 0;
  let isUp: boolean = false;
  let mid: number = 0;
  let roomId: number = 0;
  let liveStatus: number = 0;
  let verifyType: number = -1;
  let verifyDesc: string = '';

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
      pos = sl.nextPos;
      if (sl.ok) {
        uname = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        face = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (isNewCard) {
      if (fnum === 6 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        fans = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 7 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        level = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 8 && wire === 2) {
        const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
        pos = sl.nextPos;
        if (sl.ok) {
          sign = decodeUtf8Pure(buf, sl.start, sl.end);
        }
      } else if (fnum === 9 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        isUp = v.val !== 0n;
        pos = v.nextPos;
      } else if (fnum === 10 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        archives = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 11 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        mid = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 12 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        roomId = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 14 && wire === 2) {
        const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
        pos = sl.nextPos;
        if (sl.ok) {
          const ov: OfficialVerifyDecoded = decodeOfficialVerify(buf, sl.start, sl.end);
          verifyType = ov.type;
          verifyDesc = ov.desc;
        }
      } else if (fnum === 28 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        liveStatus = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else {
        pos = skipWireField(buf, pos, wire, end);
      }
    } else {
      if (fnum === 3 && wire === 2) {
        const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
        pos = sl.nextPos;
        if (sl.ok) {
          sign = decodeUtf8Pure(buf, sl.start, sl.end);
        }
      } else if (fnum === 4 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        fans = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 5 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        archives = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 6 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        liveStatus = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 7 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        roomId = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else if (fnum === 8 && wire === 2) {
        const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
        pos = sl.nextPos;
        if (sl.ok) {
          const ov: OfficialVerifyDecoded = decodeOfficialVerify(buf, sl.start, sl.end);
          verifyType = ov.type;
          verifyDesc = ov.desc;
        }
      } else if (fnum === 12 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        isUp = v.val !== 0n;
        pos = v.nextPos;
      } else if (fnum === 14 && wire === 0) {
        const v: VarintReadResult = readVarint(buf, pos, end);
        level = Math.max(0, toSafeNumber(v.val));
        pos = v.nextPos;
      } else {
        pos = skipWireField(buf, pos, wire, end);
      }
    }
  }

  if (mid <= 0 && /^\d+$/.test(paramStr.trim())) {
    const pm: number = Number(paramStr.trim());
    if (Number.isFinite(pm) && pm > 0) {
      mid = Math.floor(pm);
    }
  }
  if (mid <= 0) {
    return null;
  }
  return {
    mid: mid,
    uname: stripBasicHtml(uname),
    face: face,
    sign: sign,
    fans: fans,
    archives: archives,
    level: level,
    isUp: isUp || archives > 0,
    roomId: roomId,
    isLive: liveStatus === 1 && roomId > 0,
    officialVerifyType: verifyType,
    officialVerifyDesc: verifyDesc
  };
}

function decodeEpisodeParam(buf: Uint8Array, start: number, end: number): number {
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const raw: string = decodeUtf8Pure(buf, sl.start, sl.end).trim();
        const n: number = Number(raw);
        if (Number.isFinite(n) && n > 0) {
          return Math.floor(n);
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return 0;
}

function decodeSearchBangumiCard(
  buf: Uint8Array,
  start: number,
  end: number,
  paramStr: string
): GrpcSearchBangumiRaw | null {
  let title: string = '';
  let cover: string = '';
  let rating: number = 0;
  let indexShow: string = '';
  let seasonTypeName: string = '';
  let seasonId: number = 0;
  let epId: number = 0;
  let styles: string = '';
  let staff: string = '';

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
      pos = sl.nextPos;
      if (sl.ok) {
        title = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        cover = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 7 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        styles = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 9 && wire === 1) {
      rating = readLittleEndianFloat64(buf, pos, end);
      pos += 8;
    } else if (fnum === 12 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        staff = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 13 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        indexShow = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 15 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        seasonTypeName = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 16 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok && epId <= 0) {
        epId = decodeEpisodeParam(buf, sl.start, sl.end);
      }
    } else if (fnum === 20 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      seasonId = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  if (seasonId <= 0 && /^\d+$/.test(paramStr.trim())) {
    const ps: number = Number(paramStr.trim());
    if (Number.isFinite(ps) && ps > 0) {
      seasonId = Math.floor(ps);
    }
  }
  if (seasonId <= 0) {
    return null;
  }
  const scoreStr: string = rating > 0 ? rating.toFixed(1) : '';
  return {
    seasonId: seasonId,
    epId: epId,
    title: stripBasicHtml(title),
    cover: cover,
    score: scoreStr,
    indexShow: indexShow,
    seasonTypeName: seasonTypeName !== '' ? seasonTypeName : '番剧',
    desc: styles !== '' ? styles : staff
  };
}

/** 解码 `bilibili.polymer.app.search.v1.SearchAllResponse` */
export function decodeSearchAllReply(buf: Uint8Array, requestKeyword: string = ''): SearchAllGrpcDecoded {
  let keyword: string = requestKeyword;
  let trackId: string = '';
  let nextCursor: string = '';
  let correctedKeyword: string = '';
  let correctionTitle: string = '';
  const videos: GrpcSearchVideoRaw[] = [];
  const authors: GrpcSearchAuthorRaw[] = [];
  const bangumis: GrpcSearchBangumiRaw[] = [];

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
      pos = sl.nextPos;
      if (sl.ok) {
        const kw: string = decodeUtf8Pure(buf, sl.start, sl.end);
        if (kw !== '') {
          keyword = kw;
        }
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        trackId = decodeUtf8Pure(buf, sl.start, sl.end);
      }
    } else if (fnum === 4 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let itemUri: string = '';
        let itemParam: string = '';
        let itemGoto: string = '';
        let itemTrackId: string = '';
        let cardField: number = 0;
        let cardStart: number = 0;
        let cardEnd: number = 0;

        let ip: number = sl.start;
        while (ip < sl.end) {
          const iTag: VarintReadResult = readVarint(buf, ip, sl.end);
          if (!iTag.ok) {
            break;
          }
          ip = iTag.nextPos;
          const ifn: number = Number(iTag.val >> 3n);
          const iwr: number = Number(iTag.val & 7n);
          if (ifn === 1 && iwr === 2) {
            const sub: ByteSliceResult = readLengthDelimited(buf, ip, sl.end);
            ip = sub.nextPos;
            if (sub.ok) {
              itemUri = decodeUtf8Pure(buf, sub.start, sub.end);
            }
          } else if (ifn === 2 && iwr === 2) {
            const sub: ByteSliceResult = readLengthDelimited(buf, ip, sl.end);
            ip = sub.nextPos;
            if (sub.ok) {
              itemParam = decodeUtf8Pure(buf, sub.start, sub.end);
            }
          } else if (ifn === 3 && iwr === 2) {
            const sub: ByteSliceResult = readLengthDelimited(buf, ip, sl.end);
            ip = sub.nextPos;
            if (sub.ok) {
              itemGoto = decodeUtf8Pure(buf, sub.start, sub.end);
            }
          } else if (ifn === 6 && iwr === 2) {
            const sub: ByteSliceResult = readLengthDelimited(buf, ip, sl.end);
            ip = sub.nextPos;
            if (sub.ok) {
              itemTrackId = decodeUtf8Pure(buf, sub.start, sub.end);
            }
          } else if ((ifn === 15 || ifn === 23 || ifn === 36 || ifn === 37 || ifn === 38) && iwr === 2) {
            const sub: ByteSliceResult = readLengthDelimited(buf, ip, sl.end);
            ip = sub.nextPos;
            if (sub.ok) {
              cardField = ifn;
              cardStart = sub.start;
              cardEnd = sub.end;
            }
          } else {
            ip = skipWireField(buf, ip, iwr, sl.end);
          }
        }

        if (cardField === 15 && cardEnd > cardStart) {
          const sug: SuggestCardDecoded = decodeSuggestKeywordCard(buf, cardStart, cardEnd);
          const extracted: string = extractCorrectedKeywordFromSuggest(
            sug.content, sug.title, requestKeyword !== '' ? requestKeyword : keyword
          );
          if (extracted !== '') {
            correctedKeyword = extracted;
            correctionTitle = stripBasicHtml(sug.title);
          }
        } else if (cardField === 37 && cardEnd > cardStart && (itemGoto === '' || itemGoto === 'av')) {
          const v: GrpcSearchVideoRaw | null = decodeSearchVideoCard(
            buf, cardStart, cardEnd, itemParam, itemUri, itemTrackId !== '' ? itemTrackId : trackId
          );
          if (v !== null) {
            videos.push(v);
          }
        } else if ((cardField === 23 || cardField === 36) && cardEnd > cardStart) {
          const au: GrpcSearchAuthorRaw | null = decodeSearchAuthorCard(
            buf, cardStart, cardEnd, itemParam, cardField === 23
          );
          if (au !== null) {
            authors.push(au);
          }
        } else if (cardField === 38 && cardEnd > cardStart) {
          const bgm: GrpcSearchBangumiRaw | null = decodeSearchBangumiCard(buf, cardStart, cardEnd, itemParam);
          if (bgm !== null) {
            bangumis.push(bgm);
          }
        }
      }
    } else if (fnum === 11 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        nextCursor = decodePaginationReplyNext(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  return {
    keyword: keyword,
    trackId: trackId,
    nextCursor: nextCursor,
    correctedKeyword: correctedKeyword,
    correctionTitle: correctionTitle,
    videos: videos,
    authors: authors,
    bangumis: bangumis
  };
}
