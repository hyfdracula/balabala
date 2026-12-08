import { util } from '@kit.ArkTS';
import { SponsorSegment, SponsorServerStatus } from '../../common/Types';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';

export const DEFAULT_SPONSOR_SERVER: string = 'https://bsb.prts.cc';
export const SECONDARY_SPONSOR_SERVER: string = 'https://bsb.mugendaimewtype.com';
export const SPONSOR_FALLBACK_SERVERS: string[] = [
  DEFAULT_SPONSOR_SERVER,
  SECONDARY_SPONSOR_SERVER
];

const LEGACY_DISCONTINUED_HOSTS: string[] = [
  'bsbsb.top',
  'www.bsbsb.top'
];

export function normalizeSponsorServer(raw: string): string {
  let clean: string = raw.trim();
  if (clean === '') {
    return DEFAULT_SPONSOR_SERVER;
  }
  while (clean.endsWith('/')) {
    clean = clean.slice(0, clean.length - 1);
  }
  const lower: string = clean.toLowerCase();
  if (lower.endsWith('/api/skipsegments')) {
    clean = clean.slice(0, clean.length - '/api/skipsegments'.length);
  } else if (lower.endsWith('/api/status')) {
    clean = clean.slice(0, clean.length - '/api/status'.length);
  } else if (lower.endsWith('/api')) {
    clean = clean.slice(0, clean.length - '/api'.length);
  }
  while (clean.endsWith('/')) {
    clean = clean.slice(0, clean.length - 1);
  }
  if (clean === '') {
    return DEFAULT_SPONSOR_SERVER;
  }
  if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
    clean = 'https://' + clean;
  }
  return clean;
}

function extractHostLabel(baseUrl: string): string {
  const noProto: string = baseUrl.replace(/^https?:\/\//i, '');
  const slashIdx: number = noProto.indexOf('/');
  return slashIdx >= 0 ? noProto.slice(0, slashIdx) : noProto;
}

export function isLegacyDiscontinuedSponsorServer(raw: string): boolean {
  const host: string = extractHostLabel(normalizeSponsorServer(raw)).toLowerCase();
  for (let i = 0; i < LEGACY_DISCONTINUED_HOSTS.length; i++) {
    if (host === LEGACY_DISCONTINUED_HOSTS[i]) {
      return true;
    }
  }
  return false;
}

export function migrateLegacySponsorServer(raw: string): string {
  const normalized: string = normalizeSponsorServer(raw);
  if (isLegacyDiscontinuedSponsorServer(normalized)) {
    return DEFAULT_SPONSOR_SERVER;
  }
  return normalized;
}

function isBuiltinSponsorServer(baseUrl: string): boolean {
  const clean: string = normalizeSponsorServer(baseUrl).toLowerCase();
  for (let i = 0; i < SPONSOR_FALLBACK_SERVERS.length; i++) {
    if (SPONSOR_FALLBACK_SERVERS[i].toLowerCase() === clean) {
      return true;
    }
  }
  return false;
}

export interface SponsorCategoryMeta {
  id: string;
  label: string;
  color: string;
  defaultAction: string; // 'auto' | 'manual' | 'bar' | 'off'
}

export interface SponsorSubmitResult {
  ok: boolean;
  statusCode: number;
  message: string;
  segments: SponsorSegment[];
}

export interface SponsorVoteResult {
  ok: boolean;
  statusCode: number;
  message: string;
}

export const SPONSOR_SUBMIT_CATEGORIES: SponsorCategoryMeta[] = [
  { id: 'sponsor', label: '赞助/恰饭', color: '#10B981', defaultAction: 'auto' },
  { id: 'selfpromo', label: '无偿/自我推广', color: '#F59E0B', defaultAction: 'manual' },
  { id: 'interaction', label: '三连/互动提醒', color: '#EC4899', defaultAction: 'manual' },
  { id: 'intro', label: '过场/开场动画', color: '#06B6D4', defaultAction: 'manual' },
  { id: 'outro', label: '鸣谢/结束画面', color: '#3B82F6', defaultAction: 'manual' },
  { id: 'preview', label: '回顾/概要', color: '#0EA5E9', defaultAction: 'bar' },
  { id: 'music_offtopic', label: '音乐:非音乐部分', color: '#F97316', defaultAction: 'auto' },
  { id: 'filler', label: '填充内容/离题', color: '#8B5CF6', defaultAction: 'auto' }
];

/** 生成符合 BilibiliSponsorBlock 协议要求（≥30字符）的随机私人用户 ID */
export function generateSponsorUserId(): string {
  const chars: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  let out: string = '';
  const tsPart: string = Date.now().toString(36);
  for (let i = 0; i < 36; i++) {
    const idx: number = Math.floor(Math.random() * chars.length);
    out += chars.charAt(idx);
  }
  return (out.slice(0, 28) + tsPart).slice(0, 36).padEnd(36, 'a');
}

export function isValidSponsorUserId(raw: string): boolean {
  const clean: string = raw.trim();
  return clean.length >= 30 && clean.length <= 128 && !/\s/.test(clean);
}

export const SPONSOR_CATEGORIES: SponsorCategoryMeta[] = [
  { id: 'sponsor', label: '赞助/恰饭', color: '#10B981', defaultAction: 'auto' },
  { id: 'selfpromo', label: '无偿/自我推广', color: '#F59E0B', defaultAction: 'manual' },
  { id: 'interaction', label: '三连/互动提醒', color: '#EC4899', defaultAction: 'manual' },
  { id: 'intro', label: '过场/开场动画', color: '#06B6D4', defaultAction: 'manual' },
  { id: 'outro', label: '鸣谢/结束画面', color: '#3B82F6', defaultAction: 'manual' },
  { id: 'preview', label: '回顾/概要', color: '#0EA5E9', defaultAction: 'bar' },
  { id: 'music_offtopic', label: '音乐:非音乐部分', color: '#F97316', defaultAction: 'auto' },
  { id: 'filler', label: '填充内容/前黑/后黑', color: '#8B5CF6', defaultAction: 'auto' },
  { id: 'tangents', label: '离题闲聊/玩笑', color: '#A855F7', defaultAction: 'off' }
];

export function defaultSponsorActions(): Record<string, string> {
  const m: Record<string, string> = {};
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    m[SPONSOR_CATEGORIES[i].id] = SPONSOR_CATEGORIES[i].defaultAction;
  }
  return m;
}

export function sponsorActionLabel(action: string): string {
  if (action === 'auto') {
    return '自动跳过';
  }
  if (action === 'manual') {
    return '手动跳过';
  }
  if (action === 'bar') {
    return '进度条展示';
  }
  return '不启用';
}

/** 统一解析空降片段生效策略，兼容 filler 与 tangents 共用服务端 filler 类别 */
export function resolveSponsorAction(actions: Record<string, string> | undefined, category: string): string {
  if (actions !== undefined) {
    const direct: string | undefined = actions[category];
    if (direct !== undefined && direct !== 'off') {
      return direct;
    }
    if (category === 'filler') {
      const tangentAct: string | undefined = actions['tangents'];
      if (tangentAct !== undefined && tangentAct !== 'off') {
        return tangentAct;
      }
    }
    if (direct !== undefined) {
      return direct;
    }
  }
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    if (SPONSOR_CATEGORIES[i].id === category) {
      return SPONSOR_CATEGORIES[i].defaultAction;
    }
  }
  return 'manual';
}

/** 判断当前播放时间（秒）是否命中空降片段（兼容 1 秒短片段，并避免贴近尾端重复触发） */
export function isSponsorSegmentHit(sec: number, seg: SponsorSegment): boolean {
  const upperBound: number = Math.max(seg.startSec + 0.25, seg.endSec - 0.35);
  return sec >= seg.startSec && sec < upperBound && seg.endSec > sec + 0.15;
}

function categoryLabel(cat: string): string {
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    if (SPONSOR_CATEGORIES[i].id === cat) {
      return SPONSOR_CATEGORIES[i].label;
    }
  }
  if (cat === 'exclusive_access' || cat === 'poi_highlight') {
    return '高能/精彩时刻';
  }
  return '空降片段';
}

function categoryColor(cat: string): string {
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    if (SPONSOR_CATEGORIES[i].id === cat) {
      return SPONSOR_CATEGORIES[i].color;
    }
  }
  return '#8B5CF6';
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

function decodeUtf8Bytes(buf: ArrayBuffer | null): string {
  if (buf === null || buf.byteLength === 0) {
    return '';
  }
  try {
    const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
    return dec.decodeToString(new Uint8Array(buf));
  } catch (_e) {
    const bytes: Uint8Array = new Uint8Array(buf);
    let text: string = '';
    for (let i = 0; i < bytes.length; i++) {
      text += String.fromCharCode(bytes[i]);
    }
    return text;
  }
}

function looksLikeHtml(text: string): boolean {
  const trimmed: string = text.trim().toLowerCase();
  if (trimmed === '') {
    return false;
  }
  return trimmed.startsWith('<!doctype') ||
    trimmed.startsWith('<html') ||
    trimmed.startsWith('<head') ||
    trimmed.indexOf('<title>') >= 0 ||
    trimmed.indexOf('</html>') >= 0;
}

interface SegmentQueryOutcome {
  reachable: boolean;
  segments: SponsorSegment[];
}

/**
 * 空降助手客户端（默认社区可用节点，内置自动容灾回退与自定义镜像支持）：
 * - 完整支持 9 大类别独立策略（自动跳过 / 手动跳过 / 进度条展示 / 不启用）；
 * - 剥离 B 站 Cookie / Referer，避免向第三方节点泄露账号凭据；
 * - 实时探测所选节点健康状态、延迟、数据库与 Redis 指标（严格校验 JSON / 非 HTML 响应，杜绝失效站点误报在线）。
 */
export class SponsorBlockApi {
  private static customServerUrl: string = DEFAULT_SPONSOR_SERVER;
  private static activeBuiltinUrl: string = DEFAULT_SPONSOR_SERVER;

  private static requestHeaders(skipCache: boolean = false): Record<string, string> {
    const headers: Record<string, string> = {
      '__no_cookie__': '1',
      'origin': 'BalaBala',
      'x-ext-version': '1.0.0'
    };
    if (skipCache) {
      headers['x-skip-cache'] = '1';
    }
    return headers;
  }

  static setServerUrl(raw: string): void {
    const clean: string = normalizeSponsorServer(raw);
    SponsorBlockApi.customServerUrl = clean;
    if (isBuiltinSponsorServer(clean)) {
      SponsorBlockApi.activeBuiltinUrl = clean;
    }
  }

  static getServerUrl(): string {
    return SponsorBlockApi.customServerUrl;
  }

  private static buildServerCandidates(serverOverride?: string): string[] {
    const configured: string = normalizeSponsorServer(
      serverOverride !== undefined ? serverOverride : SponsorBlockApi.customServerUrl
    );
    const out: string[] = [];
    const addUnique = (u: string): void => {
      for (let i = 0; i < out.length; i++) {
        if (out[i].toLowerCase() === u.toLowerCase()) {
          return;
        }
      }
      out.push(u);
    };

    if (isLegacyDiscontinuedSponsorServer(configured)) {
      addUnique(SponsorBlockApi.activeBuiltinUrl);
      for (let i = 0; i < SPONSOR_FALLBACK_SERVERS.length; i++) {
        addUnique(SPONSOR_FALLBACK_SERVERS[i]);
      }
      return out;
    }

    if (isBuiltinSponsorServer(configured)) {
      if (configured.toLowerCase() === DEFAULT_SPONSOR_SERVER.toLowerCase() &&
        SponsorBlockApi.activeBuiltinUrl.toLowerCase() !== configured.toLowerCase()) {
        addUnique(SponsorBlockApi.activeBuiltinUrl);
      }
      addUnique(configured);
      for (let i = 0; i < SPONSOR_FALLBACK_SERVERS.length; i++) {
        addUnique(SPONSOR_FALLBACK_SERVERS[i]);
      }
      return out;
    }

    // 用户显式配置的自定义/自建镜像优先且仅请求该镜像
    addUnique(configured);
    return out;
  }

  private static parseSegmentsJson(
    text: string,
    actions: Record<string, string> | undefined,
    filterCid: number
  ): SponsorSegment[] | null {
    try {
      const parsed = JSON.parse(text) as Object;
      if (!Array.isArray(parsed)) {
        return null;
      }
      const list: Object[] = parsed as Object[];
      const out: SponsorSegment[] = [];
      const seenUuid: Set<string> = new Set<string>();
      const cidStr: string = filterCid > 0 ? String(filterCid) : '';
      for (let i = 0; i < list.length; i++) {
        const obj: Record<string, Object> | null = asObj(list[i]);
        if (obj === null) {
          continue;
        }
        const seg = obj['segment'] as number[] | undefined;
        const actionType: string = String(obj['actionType'] ?? 'skip');
        if ((actionType !== 'skip' && actionType !== 'mute') || !Array.isArray(seg) || seg.length < 2) {
          continue;
        }
        if (cidStr !== '') {
          const rawSegCid: Object | undefined = obj['cid'];
          const segCid: string = rawSegCid !== undefined && rawSegCid !== null ? String(rawSegCid).trim() : '';
          if (segCid !== '' && segCid !== '0' && segCid !== cidStr) {
            continue;
          }
        }
        const startSec: number = Number(seg[0]);
        const endSec: number = Number(seg[1]);
        const cat: string = String(obj['category'] ?? 'sponsor');
        if (resolveSponsorAction(actions, cat) === 'off') {
          continue;
        }
        const uuid: string = String(obj['UUID'] ?? ('sb_' + i));
        if (seenUuid.has(uuid)) {
          continue;
        }
        if (Number.isFinite(startSec) && Number.isFinite(endSec) && endSec > startSec + 0.3) {
          seenUuid.add(uuid);
          out.push({
            uuid: uuid,
            startSec: startSec,
            endSec: endSec,
            category: cat,
            label: categoryLabel(cat),
            color: categoryColor(cat),
            skipped: false
          });
        }
      }
      out.sort((a: SponsorSegment, b: SponsorSegment) => a.startSec - b.startSec);
      return out;
    } catch (_e) {
      return null;
    }
  }

  private static async querySegmentsFromServer(
    base: string,
    bvid: string,
    cid: number,
    catsJson: string,
    actions: Record<string, string> | undefined,
    filterCid: number,
    skipCache: boolean = false
  ): Promise<SegmentQueryOutcome> {
    const url: string = base + '/api/skipSegments?videoID=' + encodeURIComponent(bvid) +
      (cid > 0 ? '&cid=' + encodeURIComponent(String(cid)) : '') +
      '&categories=' + encodeURIComponent(catsJson);
    const res: HttpBytesResult = await BiliHttp.getBytes(url, SponsorBlockApi.requestHeaders(skipCache));
    if (res.statusCode <= 0) {
      return { reachable: false, segments: [] };
    }
    const text: string = decodeUtf8Bytes(res.data);
    if (res.statusCode === 200) {
      if (looksLikeHtml(text)) {
        return { reachable: false, segments: [] };
      }
      const parsed: SponsorSegment[] | null = SponsorBlockApi.parseSegmentsJson(text, actions, filterCid);
      if (parsed === null) {
        return { reachable: false, segments: [] };
      }
      return { reachable: true, segments: parsed };
    }
    // 标准 SponsorBlock 服务端在无片段时返回纯文本 404（非 HTML 404 页）
    if (res.statusCode === 404 && !looksLikeHtml(text)) {
      return { reachable: true, segments: [] };
    }
    return { reachable: false, segments: [] };
  }

  static async fetchSegments(
    bvid: string,
    cid: number,
    actions?: Record<string, string>,
    serverOverride?: string,
    allowNoCidFallback: boolean = true,
    skipCache: boolean = false
  ): Promise<SponsorSegment[]> {
    if (bvid === '') {
      return [];
    }
    const cats: string[] = [];
    const seenCats: Set<string> = new Set<string>();
    for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
      const id: string = SPONSOR_CATEGORIES[i].id;
      const act: string = actions !== undefined && actions[id] !== undefined
        ? actions[id]
        : SPONSOR_CATEGORIES[i].defaultAction;
      if (act !== 'off') {
        const apiCat: string = id === 'tangents' ? 'filler' : id;
        if (!seenCats.has(apiCat)) {
          seenCats.add(apiCat);
          cats.push(apiCat);
        }
      }
    }
    if (cats.length === 0) {
      return [];
    }
    const catsJson: string = JSON.stringify(cats);
    const candidates: string[] = SponsorBlockApi.buildServerCandidates(serverOverride);

    for (let i = 0; i < candidates.length; i++) {
      const base: string = candidates[i];
      const primary: SegmentQueryOutcome = await SponsorBlockApi.querySegmentsFromServer(
        base,
        bvid,
        cid,
        catsJson,
        actions,
        cid,
        skipCache
      );
      if (!primary.reachable) {
        continue;
      }
      if (isBuiltinSponsorServer(base)) {
        SponsorBlockApi.activeBuiltinUrl = base;
      }
      if (primary.segments.length > 0 || cid <= 0 || !allowNoCidFallback) {
        return primary.segments;
      }
      // 部分历史投稿或社区库片段未写入 cid：单 P 场景回退不带 cid 查询，并严格按 cid 匹配/空 cid 过滤防止分 P 串台
      const fallback: SegmentQueryOutcome = await SponsorBlockApi.querySegmentsFromServer(
        base,
        bvid,
        0,
        catsJson,
        actions,
        cid,
        skipCache
      );
      return fallback.reachable ? fallback.segments : [];
    }
    return [];
  }

  /** 向小电视空降助手服务器自主提交片段（POST /api/skipSegments），内置多节点容灾与清晰状态码映射 */
  static async submitSegment(
    bvid: string,
    cid: number,
    startSec: number,
    endSec: number,
    category: string,
    actionType: string,
    videoDurationSec: number,
    userId: string,
    serverOverride?: string
  ): Promise<SponsorSubmitResult> {
    const cleanBvid: string = bvid.trim();
    const cleanUid: string = userId.trim();
    if (cleanBvid === '') {
      return { ok: false, statusCode: 0, message: '当前视频缺少有效 BVID，暂不支持提交', segments: [] };
    }
    if (!isValidSponsorUserId(cleanUid)) {
      return { ok: false, statusCode: 0, message: '空降助手私人用户 ID 无效（需至少 30 位字符）', segments: [] };
    }
    const safeStart: number = Math.round(Math.max(0, startSec) * 1000) / 1000;
    const safeEnd: number = Math.round(Math.max(0, endSec) * 1000) / 1000;
    if (!Number.isFinite(safeStart) || !Number.isFinite(safeEnd) || safeEnd <= safeStart + 0.5) {
      return { ok: false, statusCode: 0, message: '片段终点需晚于起点至少 0.5 秒', segments: [] };
    }
    const safeDur: number = Number.isFinite(videoDurationSec) && videoDurationSec > 0
      ? Math.round(videoDurationSec * 1000) / 1000
      : 0;
    if (safeDur > 0 && safeEnd > safeDur + 2) {
      return { ok: false, statusCode: 0, message: '片段终点超出视频总时长', segments: [] };
    }

    const apiCat: string = category === 'tangents' ? 'filler' : (category.trim() !== '' ? category.trim() : 'sponsor');
    const apiAction: string = actionType === 'mute' ? 'mute' : 'skip';
    const segItem: Record<string, Object> = {
      'segment': [safeStart, safeEnd],
      'category': apiCat,
      'actionType': apiAction
    };
    const payload: Record<string, Object> = {
      'videoID': cleanBvid,
      'userID': cleanUid,
      'userAgent': 'BalaBala/1.6.2',
      'videoDuration': safeDur,
      'segments': [segItem]
    };
    if (cid > 0) {
      payload['cid'] = String(cid);
    }

    const candidates: string[] = SponsorBlockApi.buildServerCandidates(serverOverride);
    let lastCode: number = 0;
    let lastMsg: string = '无法连接到空降助手服务器，请检查网络或切换节点';

    for (let i = 0; i < candidates.length; i++) {
      const base: string = candidates[i];
      const res: HttpBytesResult = await BiliHttp.postRawJson(
        base + '/api/skipSegments',
        payload,
        SponsorBlockApi.requestHeaders(false)
      );
      const text: string = decodeUtf8Bytes(res.data).trim();
      const isHtml: boolean = looksLikeHtml(text);
      if (res.statusCode <= 0 || res.statusCode >= 500 || isHtml) {
        lastCode = res.statusCode;
        lastMsg = res.statusCode > 0 ? ('空降服务器响应异常 (HTTP ' + res.statusCode + ')') : '无法连接到空降助手服务器';
        continue;
      }
      if (isBuiltinSponsorServer(base)) {
        SponsorBlockApi.activeBuiltinUrl = base;
      }
      if (res.statusCode === 200) {
        const created: SponsorSegment[] = [];
        try {
          const parsed = JSON.parse(text) as Object;
          if (Array.isArray(parsed)) {
            const arr: Object[] = parsed as Object[];
            for (let k = 0; k < arr.length; k++) {
              const obj: Record<string, Object> | null = asObj(arr[k]);
              if (obj === null) {
                continue;
              }
              const sArr = obj['segment'] as number[] | undefined;
              const s0: number = Array.isArray(sArr) && sArr.length >= 2 ? Number(sArr[0]) : safeStart;
              const s1: number = Array.isArray(sArr) && sArr.length >= 2 ? Number(sArr[1]) : safeEnd;
              const catStr: string = String(obj['category'] ?? apiCat);
              const uuidStr: string = String(obj['UUID'] ?? ('local_' + Date.now() + '_' + k));
              created.push({
                uuid: uuidStr,
                startSec: Number.isFinite(s0) ? s0 : safeStart,
                endSec: Number.isFinite(s1) ? s1 : safeEnd,
                category: catStr,
                label: categoryLabel(catStr),
                color: categoryColor(catStr),
                skipped: false
              });
            }
          }
        } catch (_pe) {
        }
        if (created.length === 0) {
          created.push({
            uuid: 'local_' + String(Date.now()),
            startSec: safeStart,
            endSec: safeEnd,
            category: apiCat,
            label: categoryLabel(apiCat),
            color: categoryColor(apiCat),
            skipped: false
          });
        }
        return {
          ok: true,
          statusCode: 200,
          message: '空降片段已提交至社区服务器',
          segments: created
        };
      }
      const detail: string = text.length > 0 && text.length <= 160 ? text : '';
      if (res.statusCode === 409) {
        return { ok: false, statusCode: 409, message: '该时间段已有重复提交，无需重复上报', segments: [] };
      }
      if (res.statusCode === 429) {
        return { ok: false, statusCode: 429, message: '提交过于频繁，请稍后再试', segments: [] };
      }
      if (res.statusCode === 403) {
        return { ok: false, statusCode: 403, message: detail !== '' ? ('审核拒绝：' + detail) : '被服务器自动审核规则拦截', segments: [] };
      }
      if (res.statusCode === 400) {
        return { ok: false, statusCode: 400, message: detail !== '' ? ('参数校验未通过：' + detail) : '提交参数有误，请核对片段起止时间', segments: [] };
      }
      return {
        ok: false,
        statusCode: res.statusCode,
        message: '提交失败 (HTTP ' + res.statusCode + ')' + (detail !== '' ? ('：' + detail) : ''),
        segments: []
      };
    }

    return { ok: false, statusCode: lastCode, message: lastMsg, segments: [] };
  }

  /** 对社区空降片段投票（type: 1=赞同有效, 0=点踩无效, 20=撤销投票） */
  static async voteSegment(
    uuid: string,
    userId: string,
    voteType: number,
    serverOverride?: string
  ): Promise<SponsorVoteResult> {
    const cleanUuid: string = uuid.trim();
    const cleanUid: string = userId.trim();
    if (cleanUuid === '' || cleanUuid.startsWith('local_')) {
      return { ok: false, statusCode: 0, message: '该片段暂无服务端 UUID' };
    }
    if (!isValidSponsorUserId(cleanUid)) {
      return { ok: false, statusCode: 0, message: '空降助手私人用户 ID 无效' };
    }
    const payload: Record<string, Object> = {
      'UUID': cleanUuid,
      'userID': cleanUid,
      'type': voteType
    };
    const candidates: string[] = SponsorBlockApi.buildServerCandidates(serverOverride);
    let lastCode: number = 0;
    for (let i = 0; i < candidates.length; i++) {
      const base: string = candidates[i];
      const res: HttpBytesResult = await BiliHttp.postRawJson(
        base + '/api/voteOnSponsorTime',
        payload,
        SponsorBlockApi.requestHeaders(false)
      );
      const text: string = decodeUtf8Bytes(res.data).trim();
      if (res.statusCode <= 0 || res.statusCode >= 500 || looksLikeHtml(text)) {
        lastCode = res.statusCode;
        continue;
      }
      if (res.statusCode === 200) {
        return {
          ok: true,
          statusCode: 200,
          message: voteType === 1 ? '已赞同该片段' : (voteType === 0 ? '已反馈该片段无效' : '已撤销投票')
        };
      }
      const detail: string = text.length > 0 && text.length <= 140 ? text : '';
      return {
        ok: false,
        statusCode: res.statusCode,
        message: detail !== '' ? detail : ('投票失败 (HTTP ' + res.statusCode + ')')
      };
    }
    return {
      ok: false,
      statusCode: lastCode,
      message: lastCode > 0 ? ('服务器响应异常 (HTTP ' + lastCode + ')') : '无法连接空降助手服务器'
    };
  }

  /** 实时检测当前空降助手服务器延迟与服务健康指标（兼容自定义镜像站，拒绝失效 HTML 404 误报在线） */
  static async fetchServerStatus(serverOverride?: string): Promise<SponsorServerStatus> {
    const base: string = normalizeSponsorServer(serverOverride !== undefined ? serverOverride : SponsorBlockApi.customServerUrl);
    const hostLabel: string = extractHostLabel(base);
    const isBuiltin: boolean = isBuiltinSponsorServer(base);
    const t0: number = Date.now();
    const statusRes: HttpBytesResult = await BiliHttp.getBytes(base + '/api/status', SponsorBlockApi.requestHeaders());
    const rtt: number = Date.now() - t0;

    if (statusRes.ok && statusRes.statusCode === 200) {
      const statusText: string = decodeUtf8Bytes(statusRes.data);
      if (!looksLikeHtml(statusText)) {
        try {
          const parsedObj: Record<string, Object> | null = asObj(JSON.parse(statusText) as Object);
          if (parsedObj !== null &&
            (parsedObj['uptime'] !== undefined ||
              parsedObj['processTime'] !== undefined ||
              parsedObj['db'] !== undefined ||
              parsedObj['hostname'] !== undefined)) {
            const pg: Record<string, Object> | null = asObj(parsedObj['postgresStats']);
            const loadArr = parsedObj['loadavg'];
            let loadStr: string = '--';
            if (Array.isArray(loadArr) && loadArr.length > 0) {
              loadStr = Number(loadArr[0] ?? 0).toFixed(2);
            }
            if (isBuiltin) {
              SponsorBlockApi.activeBuiltinUrl = base;
            }
            return {
              ok: true,
              hostname: hostLabel,
              role: isBuiltin ? 'primary' : String(parsedObj['role'] ?? 'custom_full'),
              rttMs: rtt,
              processTimeMs: Math.round(Number(parsedObj['processTime'] ?? 0)),
              redisTimeMs: Math.round(Number(parsedObj['redisProcessTime'] ?? 0)),
              dbAvgReadMs: pg !== null ? Math.round(Number(pg['avgReadTime'] ?? 0) * 10) / 10 : 0,
              connections: Math.round(Number(parsedObj['connections'] ?? 0)),
              loadAvg: loadStr,
              uptimeHours: Math.round(Number(parsedObj['uptime'] ?? 0) / 3600),
              checkedAt: Date.now(),
              errorMsg: ''
            };
          }
        } catch (_e) {
        }
      }
    }

    // 部分自建/第三方空降镜像未开放 /api/status，回退探测 /api/skipSegments（严格排除 HTML 404 停服页）
    const t1: number = Date.now();
    const probe: HttpBytesResult = await BiliHttp.getBytes(
      base + '/api/skipSegments?videoID=BV1xx411c7mD&categories=' + encodeURIComponent('["sponsor"]'),
      SponsorBlockApi.requestHeaders()
    );
    const probeRtt: number = Date.now() - t1;
    if (probe.ok) {
      const probeText: string = decodeUtf8Bytes(probe.data);
      const isHtml: boolean = looksLikeHtml(probeText);
      let probeValid: boolean = false;
      if (probe.statusCode === 200 && !isHtml) {
        try {
          probeValid = Array.isArray(JSON.parse(probeText) as Object);
        } catch (_pe) {
          probeValid = false;
        }
      } else if (probe.statusCode === 404 && !isHtml) {
        probeValid = true;
      }
      if (probeValid) {
        if (isBuiltin) {
          SponsorBlockApi.activeBuiltinUrl = base;
        }
        return {
          ok: true,
          hostname: hostLabel,
          role: 'custom',
          rttMs: probeRtt,
          processTimeMs: 0,
          redisTimeMs: 0,
          dbAvgReadMs: 0,
          connections: 0,
          loadAvg: '--',
          uptimeHours: 0,
          checkedAt: Date.now(),
          errorMsg: ''
        };
      }
    }

    const failCode: number = probe.statusCode > 0 ? probe.statusCode : statusRes.statusCode;
    const discontinuedTip: string = isLegacyDiscontinuedSponsorServer(base)
      ? '原官服 bsbsb.top 已停止维护，请切换至下方可用社区节点或自建镜像'
      : (failCode > 0
        ? ('接口响应异常 (HTTP ' + failCode + ')：' + hostLabel)
        : ('无法连接到空降助手服务器：' + hostLabel));

    return {
      ok: false,
      hostname: hostLabel,
      role: 'primary',
      rttMs: rtt,
      processTimeMs: 0,
      redisTimeMs: 0,
      dbAvgReadMs: 0,
      connections: 0,
      loadAvg: '--',
      uptimeHours: 0,
      checkedAt: Date.now(),
      errorMsg: discontinuedTip
    };
  }
}
