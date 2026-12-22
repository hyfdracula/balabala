import { BangumiCardItem, SearchUpItem, VideoCardItem } from '../../common/Types';

/**
 * 搜索结果页顶部「精确匹配 UP 主」决策与排序纯逻辑规则（零 SDK 依赖，可直接由 Node 单测验证）：
 * - 对齐官方客户端综合搜索体验：当用户输入精确 UP 主昵称、本地备注、UID，或高置信度作者主导简称时，
 *   在默认结果页顶部直接呈现该 UP 主直达卡片；
 * - 对通用短词（如「手机」「美食」「测试」）与休眠/零投稿账号施加质量守卫，防止顶部误弹无关用户；
 * - 同步提供 `bili_user` 列表稳定提权排序与番剧置顶区相对顺序仲裁。
 */

export type FeaturedUpMatchKind =
  | 'none'
  | 'exact_uid'
  | 'exact_name'
  | 'exact_remark'
  | 'loose_name'
  | 'author_dominant';

export interface SearchUpUidQuery {
  uid: number;
  explicitPrefix: boolean;
  digitLen: number;
}

export interface FeaturedUpDecision {
  up: SearchUpItem | null;
  matchKind: FeaturedUpMatchKind;
  ownerVideoHits: number;
}

export interface FeaturedUpResolveOptions {
  query: string;
  ups: SearchUpItem[];
  videos: VideoCardItem[];
  videoOrder: string;
  videoDuration: number;
  wordFilterActive: boolean;
  getRemark?: (mid: number) => string;
}

export const EMPTY_FEATURED_UP_DECISION: FeaturedUpDecision = {
  up: null,
  matchKind: 'none',
  ownerVideoHits: 0
};

interface RankedUpCandidate {
  up: SearchUpItem;
  index: number;
  tier: number;
  matchKind: FeaturedUpMatchKind;
  ownerVideoHits: number;
  isOfficial: boolean;
}

interface UpSortEntry {
  up: SearchUpItem;
  tier: number;
  idx: number;
}

/** 将全角 ASCII 字符与全角空格归一为半角字符 */
function toHalfWidthAscii(raw: string): string {
  let out: string = '';
  for (let i = 0; i < raw.length; i++) {
    const code: number = raw.charCodeAt(i);
    if (code === 0x3000) {
      out += ' ';
    } else if (code >= 0xFF01 && code <= 0xFF5E) {
      out += String.fromCharCode(code - 0xFEE0);
    } else {
      out += raw.charAt(i);
    }
  }
  return out;
}

/** 规范化搜索词/昵称：去 HTML 标签、全角转半角、折叠空白、小写 */
export function normalizeSearchUpText(raw: string): string {
  if (raw === '') {
    return '';
  }
  const stripped: string = raw.replace(/<[^>]+>/g, '');
  const half: string = toHalfWidthAscii(stripped);
  return half.replace(/[\u200B-\u200D\uFEFF]/g, '').replace(/\s+/g, ' ').trim().toLowerCase();
}

/** 去空白紧凑规范化（用于忽略中英文间额外空格，如「小约翰 可汗」匹配「小约翰可汗」） */
export function normalizeSearchUpCompact(raw: string): string {
  return normalizeSearchUpText(raw).replace(/\s+/g, '');
}

/** 去装饰性标点/分隔符规范化（用于「LKS」匹配「-LKs-」等含包裹符号的昵称） */
export function normalizeSearchUpLoose(raw: string): string {
  const compact: string = normalizeSearchUpCompact(raw);
  if (compact === '') {
    return '';
  }
  return compact.replace(/[\-_·•・.。/\\|()\[\]【】（）「」『』<>《》!！?？:：;；,，、~～@#&*+'"`“”‘’]/g, '');
}

/** 解析可能的 UID 检索词（支持「UID:946974」「uid 946974」或纯数字） */
export function extractSearchUpUid(rawQuery: string): SearchUpUidQuery {
  const norm: string = normalizeSearchUpText(rawQuery);
  if (norm === '') {
    return { uid: 0, explicitPrefix: false, digitLen: 0 };
  }
  const prefixed: RegExpMatchArray | null = norm.match(/^uid\s*[:#-]?\s*(\d{1,12})$/i);
  if (prefixed !== null && prefixed.length > 1) {
    const digits: string = prefixed[1];
    const uid: number = Number(digits);
    if (Number.isFinite(uid) && uid > 0) {
      return { uid: Math.floor(uid), explicitPrefix: true, digitLen: digits.length };
    }
  }
  const pure: RegExpMatchArray | null = norm.match(/^(\d{1,12})$/);
  if (pure !== null && pure.length > 1) {
    const digits: string = pure[1];
    const uid: number = Number(digits);
    if (Number.isFinite(uid) && uid > 0) {
      return { uid: Math.floor(uid), explicitPrefix: false, digitLen: digits.length };
    }
  }
  return { uid: 0, explicitPrefix: false, digitLen: 0 };
}

/**
 * 为 `search_type=bili_user` 计算实际发送给服务端的查询词：
 * - 显式输入「UID:946974」或「uid 946974」时去掉前缀，仅传纯数字 UID 给用户搜索接口，提升命中率；
 * - 其余关键词原样透传。
 */
export function resolveBiliUserSearchKeyword(rawQuery: string): string {
  const clean: string = rawQuery.trim();
  const uidInfo: SearchUpUidQuery = extractSearchUpUid(clean);
  if (uidInfo.explicitPrefix && uidInfo.uid > 0) {
    return String(uidInfo.uid);
  }
  return clean;
}

function isOfficialVerifiedUp(up: SearchUpItem): boolean {
  const vt: number | undefined = up.officialVerifyType;
  return vt !== undefined && (vt === 0 || vt === 1);
}

function isUpLiveNow(up: SearchUpItem): boolean {
  return up.isLive === true && (up.roomId ?? 0) > 0;
}

function countOwnerVideoHits(videos: VideoCardItem[]): Map<number, number> {
  const map: Map<number, number> = new Map<number, number>();
  for (let i = 0; i < videos.length; i++) {
    const mid: number = Math.floor(videos[i].ownerMid);
    if (mid > 0) {
      map.set(mid, (map.get(mid) ?? 0) + 1);
    }
  }
  return map;
}

function passesExactNameQualityGuard(
  up: SearchUpItem,
  queryCompactLen: number,
  ownerHits: number,
  totalVideos: number
): boolean {
  const official: boolean = isOfficialVerifiedUp(up);
  const live: boolean = isUpLiveNow(up);
  if (queryCompactLen < 2) {
    return official || up.fans >= 10000;
  }
  if (official || live || up.fans >= 1000 || ownerHits >= 1) {
    return true;
  }
  if (queryCompactLen >= 4 && (up.videos > 0 || up.fans >= 50 || up.isUpuser === true)) {
    return true;
  }
  if (totalVideos === 0 && (up.videos > 0 || up.fans > 0 || up.isUpuser === true)) {
    return true;
  }
  return false;
}

function compareRankedCandidates(a: RankedUpCandidate, b: RankedUpCandidate): number {
  if (a.tier !== b.tier) {
    return a.tier - b.tier;
  }
  const aHasVideo: number = a.ownerVideoHits > 0 ? 1 : 0;
  const bHasVideo: number = b.ownerVideoHits > 0 ? 1 : 0;
  if (aHasVideo !== bHasVideo) {
    return bHasVideo - aHasVideo;
  }
  if (a.isOfficial !== b.isOfficial) {
    return a.isOfficial ? -1 : 1;
  }
  if (a.up.fans !== b.up.fans) {
    return b.up.fans - a.up.fans;
  }
  return a.index - b.index;
}

function classifyUpSortTier(
  up: SearchUpItem,
  qText: string,
  qCompact: string,
  qLoose: string,
  uidInfo: SearchUpUidQuery,
  localRemark: string
): number {
  if (uidInfo.uid > 0 && up.mid === uidInfo.uid && (uidInfo.explicitPrefix || uidInfo.digitLen >= 5)) {
    return 0;
  }
  const uText: string = normalizeSearchUpText(up.uname);
  const uCompact: string = normalizeSearchUpCompact(up.uname);
  if (uText !== '' && uText === qText) {
    return 1;
  }
  if (qCompact.length >= 2 && uCompact !== '' && uCompact === qCompact) {
    return 2;
  }
  const rText: string = normalizeSearchUpText(localRemark);
  if (rText !== '' && rText === qText) {
    return 3;
  }
  const uLoose: string = normalizeSearchUpLoose(up.uname);
  if (qLoose.length >= 2 && uLoose !== '' && uLoose === qLoose) {
    return 4;
  }
  return 99;
}

/**
 * 对 `bili_user` 返回结果做稳定提权排序：
 * - 精确 UID / 精确昵称 / 本地备注 / 去符号精确昵称置顶；
 * - 其余非精确项严格保持 B 站服务端原始相关性顺序。
 */
export function sortSearchUpsByKeyword(
  ups: SearchUpItem[],
  rawQuery: string,
  getRemark?: (mid: number) => string
): SearchUpItem[] {
  if (ups.length <= 1) {
    return ups.slice();
  }
  const qText: string = normalizeSearchUpText(rawQuery);
  if (qText === '') {
    return ups.slice();
  }
  const qCompact: string = normalizeSearchUpCompact(rawQuery);
  const qLoose: string = normalizeSearchUpLoose(rawQuery);
  const uidInfo: SearchUpUidQuery = extractSearchUpUid(rawQuery);

  const entries: UpSortEntry[] = [];
  let hasPromoted: boolean = false;
  for (let i = 0; i < ups.length; i++) {
    const up: SearchUpItem = ups[i];
    const remark: string = getRemark !== undefined ? getRemark(up.mid) : '';
    const tier: number = classifyUpSortTier(up, qText, qCompact, qLoose, uidInfo, remark);
    if (tier < 99) {
      hasPromoted = true;
    }
    entries.push({ up: up, tier: tier, idx: i });
  }
  if (!hasPromoted) {
    return ups.slice();
  }
  entries.sort((a: UpSortEntry, b: UpSortEntry) => {
    if (a.tier !== b.tier) {
      return a.tier - b.tier;
    }
    if (a.tier < 99) {
      const aOff: number = isOfficialVerifiedUp(a.up) ? 1 : 0;
      const bOff: number = isOfficialVerifiedUp(b.up) ? 1 : 0;
      if (aOff !== bOff) {
        return bOff - aOff;
      }
      if (a.up.fans !== b.up.fans) {
        return b.up.fans - a.up.fans;
      }
    }
    return a.idx - b.idx;
  });
  const out: SearchUpItem[] = [];
  for (let i = 0; i < entries.length; i++) {
    out.push(entries[i].up);
  }
  return out;
}

/**
 * 裁定综合/视频结果页顶部是否展示「精确匹配 UP 主」直达卡片：
 * - 仅在默认综合排序、全部时长、未开启词过滤时生效（与番剧置顶卡片行为保持一致）；
 * - 优先匹配精确 UID / 精确昵称 / 本地备注 / 去包裹符号精确昵称（附带反休眠空号质量守卫）；
 * - 若无精确命中，仅当知名/认证 UP 主的昵称包含搜索词且在当前视频结果中占绝对主导地位时（如「何同学」->「老师好我叫何同学」）降级命中。
 */
export function resolveFeaturedSearchUp(opts: FeaturedUpResolveOptions): FeaturedUpDecision {
  if (opts.ups.length === 0) {
    return EMPTY_FEATURED_UP_DECISION;
  }
  if (opts.videoOrder !== 'totalrank' || opts.videoDuration !== 0 || opts.wordFilterActive) {
    return EMPTY_FEATURED_UP_DECISION;
  }
  const qText: string = normalizeSearchUpText(opts.query);
  const qCompact: string = normalizeSearchUpCompact(opts.query);
  if (qText === '' || qCompact === '') {
    return EMPTY_FEATURED_UP_DECISION;
  }
  const qLoose: string = normalizeSearchUpLoose(opts.query);
  const uidInfo: SearchUpUidQuery = extractSearchUpUid(opts.query);
  const ownerHitsMap: Map<number, number> = countOwnerVideoHits(opts.videos);
  const totalVideos: number = opts.videos.length;

  const exactCandidates: RankedUpCandidate[] = [];
  const dominantCandidates: RankedUpCandidate[] = [];

  for (let i = 0; i < opts.ups.length; i++) {
    const up: SearchUpItem = opts.ups[i];
    if (up.mid <= 0) {
      continue;
    }
    const ownerHits: number = ownerHitsMap.get(up.mid) ?? 0;
    const official: boolean = isOfficialVerifiedUp(up);
    const live: boolean = isUpLiveNow(up);

    // 1. 精确 UID 命中（显式 UID 前缀无条件放行；纯数字需 >= 5 位且具备活跃度，避免「2026」等年份误命中）
    if (uidInfo.uid > 0 && up.mid === uidInfo.uid) {
      if (uidInfo.explicitPrefix) {
        exactCandidates.push({
          up: up,
          index: i,
          tier: 0,
          matchKind: 'exact_uid',
          ownerVideoHits: ownerHits,
          isOfficial: official
        });
        continue;
      }
      if (uidInfo.digitLen >= 5 && (official || live || up.videos > 0 || up.fans >= 100 || ownerHits > 0)) {
        exactCandidates.push({
          up: up,
          index: i,
          tier: 0,
          matchKind: 'exact_uid',
          ownerVideoHits: ownerHits,
          isOfficial: official
        });
        continue;
      }
    }

    const uText: string = normalizeSearchUpText(up.uname);
    const uCompact: string = normalizeSearchUpCompact(up.uname);

    // 2. 精确昵称命中（区分大小写/全角/多余空格）
    if ((uText !== '' && uText === qText) || (qCompact.length >= 2 && uCompact !== '' && uCompact === qCompact)) {
      if (passesExactNameQualityGuard(up, qCompact.length, ownerHits, totalVideos)) {
        exactCandidates.push({
          up: up,
          index: i,
          tier: 1,
          matchKind: 'exact_name',
          ownerVideoHits: ownerHits,
          isOfficial: official
        });
        continue;
      }
    }

    // 3. 本地 UP 备注精确命中
    const remark: string = opts.getRemark !== undefined ? opts.getRemark(up.mid) : '';
    const rText: string = normalizeSearchUpText(remark);
    const rCompact: string = normalizeSearchUpCompact(remark);
    if ((rText !== '' && rText === qText) || (qCompact.length >= 2 && rCompact !== '' && rCompact === qCompact)) {
      exactCandidates.push({
        up: up,
        index: i,
        tier: 2,
        matchKind: 'exact_remark',
        ownerVideoHits: ownerHits,
        isOfficial: official
      });
      continue;
    }

    // 4. 去包裹符号精确昵称命中（如「LKS」匹配「-LKs-」）
    const uLoose: string = normalizeSearchUpLoose(up.uname);
    if (qLoose.length >= 2 && uLoose.length >= 2 && uLoose === qLoose) {
      if (passesExactNameQualityGuard(up, qLoose.length, ownerHits, totalVideos)) {
        exactCandidates.push({
          up: up,
          index: i,
          tier: 3,
          matchKind: 'loose_name',
          ownerVideoHits: ownerHits,
          isOfficial: official
        });
        continue;
      }
    }

    // 5. 高置信度作者主导简称兜底（如「何同学」->「老师好我叫何同学」、「极客湾」->「极客湾Geekerwan」）
    if (qCompact.length >= 2 && uCompact !== '' && uCompact.indexOf(qCompact) >= 0) {
      const notable: boolean = official || up.fans >= 50000;
      const prefixDominant: boolean =
        qLoose.length >= 2 && uLoose.startsWith(qLoose) && ownerHits >= 2;
      if (notable && (ownerHits >= 3 || prefixDominant)) {
        dominantCandidates.push({
          up: up,
          index: i,
          tier: 4,
          matchKind: 'author_dominant',
          ownerVideoHits: ownerHits,
          isOfficial: official
        });
      }
    }
  }

  if (exactCandidates.length > 0) {
    exactCandidates.sort(compareRankedCandidates);
    const best: RankedUpCandidate = exactCandidates[0];
    return {
      up: best.up,
      matchKind: best.matchKind,
      ownerVideoHits: best.ownerVideoHits
    };
  }
  if (dominantCandidates.length > 0) {
    dominantCandidates.sort(compareRankedCandidates);
    const best: RankedUpCandidate = dominantCandidates[0];
    return {
      up: best.up,
      matchKind: best.matchKind,
      ownerVideoHits: best.ownerVideoHits
    };
  }
  return EMPTY_FEATURED_UP_DECISION;
}

/** 决定顶部同时存在 UP 主置顶与番剧置顶时的排列顺序 */
export function shouldPlaceFeaturedUpBeforeBangumi(
  decision: FeaturedUpDecision,
  bangumis: BangumiCardItem[],
  rawQuery: string
): boolean {
  if (decision.up === null) {
    return false;
  }
  if (decision.matchKind !== 'author_dominant') {
    return true;
  }
  if (bangumis.length === 0) {
    return true;
  }
  const qCompact: string = normalizeSearchUpCompact(rawQuery);
  const topBgmCompact: string = normalizeSearchUpCompact(bangumis[0].title);
  if (qCompact !== '' && topBgmCompact === qCompact) {
    return false;
  }
  return true;
}

/** 提取顶部 UP 卡片的单行身份/简介副标题（优先展示官方认证描述，否则回退个性签名） */
export function resolveFeaturedUpSubtitle(up: SearchUpItem): string {
  const verifyDesc: string = (up.officialVerifyDesc ?? '').replace(/\s+/g, ' ').trim();
  if (verifyDesc !== '') {
    return verifyDesc;
  }
  return up.sign.replace(/\s+/g, ' ').trim();
}
