import {
  AudioTrackItem,
  AudioUpSourceContinuation,
  AudioUpSourceCursor,
  ListenUpSourceItem,
  ListenUpSourceSortOrder,
  VideoCardItem
} from '../../common/Types';
import {
  AUDIO_LOOP_MODE_LIST,
  AUDIO_LOOP_MODE_ORDER,
  AUDIO_LOOP_MODE_PAUSE,
  AUDIO_LOOP_MODE_RANDOM,
  AUDIO_LOOP_MODE_SINGLE,
  AudioLoopMode,
  normalizeAudioLoopMode
} from '../../core/player/AudioLoopModeRules';

export {
  AudioUpSourceContinuation,
  AudioUpSourceCursor,
  ListenUpSourceItem,
  ListenUpSourceSortOrder
} from '../../common/Types';

/**
 * 「听视频」UP 主来源列表与自动跨页连播纯逻辑规则模块（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 管理 UP 主来源持久化序列化、去重增删、排序上下移、全量备份合并与数量上限；
 * 2) 解析添加弹窗输入（昵称关键词 / 纯 UID / UID:xxx / space.bilibili.com/xxx）并合并去重候选；
 * 3) 构建单 UP / 多 UP 来源音频队列、跨页自动续载去重、循环模式边界仲裁（播到页尾先续载再决定回绕或停止）；
 * 4) 统一计算「听」顶栏 5 胶囊在窄屏/标准屏/大屏与多扩展按钮下的宽度与滚动策略。
 */

export const LISTEN_UP_SOURCE_MAX_COUNT: number = 50;
export const LISTEN_UP_SOURCE_AUTO_QUEUE_CAP: number = 500;
export const LISTEN_UP_SOURCE_PREFETCH_REMAINING: number = 3;
export const LISTEN_UP_SOURCE_MULTI_MAX_UPS: number = 8;

export const LISTEN_UP_SOURCE_SORT_PUBDATE: ListenUpSourceSortOrder = 'pubdate';
export const LISTEN_UP_SOURCE_SORT_CLICK: ListenUpSourceSortOrder = 'click';

export interface ListenUpSourceCandidate {
  mid: number;
  name: string;
  face: string;
  sign: string;
  fans: number;
  videos: number;
  isFollowed: boolean;
  exactMatch: boolean;
}

export interface UpSourceSearchInputParseResult {
  kind: 'empty' | 'uid' | 'keyword';
  uid: number;
  keyword: string;
}

export interface UpSourceAppendResult {
  queue: AudioTrackItem[];
  addedCount: number;
}

export interface MultiUpSourceBatchInput {
  mid: number;
  name: string;
  face: string;
  cards: VideoCardItem[];
}

export interface UpSourcePageAdvanceMeta {
  hasMore: boolean;
  totalCount: number;
  lastAid: number;
  ok: boolean;
}

export interface ListenTopCapsuleLayoutInput {
  winWidthVp: number;
  pagePadVp: number;
  topBarWidth: string;
  btnSizeVp: number;
  extraBtnCount: number;
  audioActive: boolean;
  tabCount: number;
  mdBreakpointVp: number;
}

export interface ListenTopCapsuleLayout {
  capsuleWidthVp: number;
  scrollable: boolean;
  equalWidth: boolean;
  sizePreset: string;
}

export function normalizeListenUpSourceSortOrder(raw: string | undefined | null): ListenUpSourceSortOrder {
  return raw === LISTEN_UP_SOURCE_SORT_CLICK
    ? LISTEN_UP_SOURCE_SORT_CLICK
    : LISTEN_UP_SOURCE_SORT_PUBDATE;
}

export function listenUpSourceSortLabel(order: string | undefined | null): string {
  return normalizeListenUpSourceSortOrder(order) === LISTEN_UP_SOURCE_SORT_CLICK
    ? '最多播放'
    : '最新发布';
}

function makeUpSourceTrackKey(bvid: string, cid: number, roomId: number = 0): string {
  if (roomId > 0) {
    return 'live_' + String(roomId);
  }
  return 'av_' + bvid + '_' + String(cid);
}

export function normalizeListenUpSourceItem(raw: Object | null | undefined): ListenUpSourceItem | null {
  if (raw === null || raw === undefined || typeof raw !== 'object') {
    return null;
  }
  const rec = raw as Record<string, Object>;
  const rawMid: number = Number(rec['mid'] ?? 0);
  if (!Number.isFinite(rawMid) || rawMid <= 0) {
    return null;
  }
  const mid: number = Math.floor(rawMid);
  const rawName: string = typeof rec['name'] === 'string' ? (rec['name'] as string).trim() : '';
  const name: string = rawName !== '' ? rawName.slice(0, 48) : ('UP ' + String(mid));
  const face: string = typeof rec['face'] === 'string' ? (rec['face'] as string).trim() : '';
  const sign: string = typeof rec['sign'] === 'string' ? (rec['sign'] as string).trim().slice(0, 120) : '';
  const rawFans: number = Number(rec['fans'] ?? 0);
  const fans: number = Number.isFinite(rawFans) && rawFans > 0 ? Math.floor(rawFans) : 0;
  const rawAddedAt: number = Number(rec['addedAt'] ?? 0);
  const addedAt: number = Number.isFinite(rawAddedAt) && rawAddedAt > 0 ? Math.floor(rawAddedAt) : 0;
  const rawLastPlayedAt: number = Number(rec['lastPlayedAt'] ?? 0);
  const lastPlayedAt: number = Number.isFinite(rawLastPlayedAt) && rawLastPlayedAt > 0 ? Math.floor(rawLastPlayedAt) : 0;
  const rawTotalVideos: number = Number(rec['totalVideos'] ?? 0);
  const totalVideos: number = Number.isFinite(rawTotalVideos) && rawTotalVideos > 0 ? Math.floor(rawTotalVideos) : 0;
  const sortOrder: ListenUpSourceSortOrder = normalizeListenUpSourceSortOrder(
    typeof rec['sortOrder'] === 'string' ? (rec['sortOrder'] as string) : ''
  );
  return {
    mid: mid,
    name: name,
    face: face,
    sign: sign,
    fans: fans,
    addedAt: addedAt,
    lastPlayedAt: lastPlayedAt,
    totalVideos: totalVideos,
    sortOrder: sortOrder
  };
}

export function normalizeListenUpSources(raw: Object | null | undefined): ListenUpSourceItem[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const out: ListenUpSourceItem[] = [];
  const seen: Set<number> = new Set<number>();
  for (let i = 0; i < raw.length; i++) {
    const item: ListenUpSourceItem | null = normalizeListenUpSourceItem(raw[i] as Object);
    if (item === null || seen.has(item.mid)) {
      continue;
    }
    seen.add(item.mid);
    out.push(item);
    if (out.length >= LISTEN_UP_SOURCE_MAX_COUNT) {
      break;
    }
  }
  return out;
}

/**
 * 全量配置备份导入时的「听视频 UP 主来源」合并策略：
 * - `'overwrite'`：直接使用备份包中的规范化来源列表覆盖本机；
 * - `'merge'`：保留本机既有来源顺序与排序偏好，补齐缺失元数据并将备份包中新增的 UP 主按原顺序追加（上限 50）。
 */
export function mergeBackupListenUpSources(
  current: ListenUpSourceItem[],
  incomingRaw: Object | null | undefined,
  strategy: string = 'overwrite'
): ListenUpSourceItem[] {
  const incoming: ListenUpSourceItem[] = normalizeListenUpSources(incomingRaw);
  if (strategy !== 'merge') {
    return incoming;
  }
  const out: ListenUpSourceItem[] = normalizeListenUpSources(current as Object);
  const idxByMid: Map<number, number> = new Map<number, number>();
  for (let i = 0; i < out.length; i++) {
    idxByMid.set(out[i].mid, i);
  }
  for (let i = 0; i < incoming.length; i++) {
    const inc: ListenUpSourceItem = incoming[i];
    const existingIdx: number | undefined = idxByMid.get(inc.mid);
    if (existingIdx !== undefined) {
      const prev: ListenUpSourceItem = out[existingIdx];
      out[existingIdx] = {
        mid: prev.mid,
        name: prev.name !== ('UP ' + String(prev.mid)) ? prev.name : inc.name,
        face: prev.face !== '' ? prev.face : inc.face,
        sign: prev.sign !== '' ? prev.sign : inc.sign,
        fans: prev.fans > 0 ? prev.fans : inc.fans,
        addedAt: prev.addedAt > 0 ? prev.addedAt : inc.addedAt,
        lastPlayedAt: Math.max(prev.lastPlayedAt, inc.lastPlayedAt),
        totalVideos: prev.totalVideos > 0 ? prev.totalVideos : inc.totalVideos,
        sortOrder: prev.sortOrder
      };
      continue;
    }
    if (out.length >= LISTEN_UP_SOURCE_MAX_COUNT) {
      break;
    }
    idxByMid.set(inc.mid, out.length);
    out.push(inc);
  }
  return out;
}

export function parseListenUpSourcesJson(raw: string): ListenUpSourceItem[] {
  if (typeof raw !== 'string' || raw.trim() === '') {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    return normalizeListenUpSources(parsed);
  } catch (_e) {
    return [];
  }
}

export function serializeListenUpSources(list: ListenUpSourceItem[]): string {
  return JSON.stringify(normalizeListenUpSources(list as Object));
}

export function isUpInListenSources(list: ListenUpSourceItem[], mid: number): boolean {
  if (!Number.isFinite(mid) || mid <= 0) {
    return false;
  }
  const cleanMid: number = Math.floor(mid);
  for (let i = 0; i < list.length; i++) {
    if (list[i].mid === cleanMid) {
      return true;
    }
  }
  return false;
}

/**
 * 新增或更新听视频 UP 主来源：
 * - 若已存在同 mid，更新名称/头像/简介/粉丝数并保留原有 addedAt、totalVideos 与排序偏好；
 * - 若为新 UP 主，插在队首（方便用户立即看到刚添加的来源），超出上限时裁掉最末尾项。
 */
export function upsertListenUpSource(
  list: ListenUpSourceItem[],
  incoming: ListenUpSourceItem,
  nowMs: number = Date.now(),
  moveExistingToTop: boolean = false
): ListenUpSourceItem[] {
  const normIncoming: ListenUpSourceItem | null = normalizeListenUpSourceItem(incoming as Object);
  const current: ListenUpSourceItem[] = normalizeListenUpSources(list as Object);
  if (normIncoming === null) {
    return current;
  }
  const safeNow: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : Date.now();
  let existingIdx: number = -1;
  for (let i = 0; i < current.length; i++) {
    if (current[i].mid === normIncoming.mid) {
      existingIdx = i;
      break;
    }
  }
  if (existingIdx >= 0) {
    const prev: ListenUpSourceItem = current[existingIdx];
    const merged: ListenUpSourceItem = {
      mid: prev.mid,
      name: normIncoming.name !== ('UP ' + String(prev.mid)) ? normIncoming.name : prev.name,
      face: normIncoming.face !== '' ? normIncoming.face : prev.face,
      sign: normIncoming.sign !== '' ? normIncoming.sign : prev.sign,
      fans: normIncoming.fans > 0 ? normIncoming.fans : prev.fans,
      addedAt: prev.addedAt > 0 ? prev.addedAt : safeNow,
      lastPlayedAt: normIncoming.lastPlayedAt > 0 ? normIncoming.lastPlayedAt : prev.lastPlayedAt,
      totalVideos: normIncoming.totalVideos > 0 ? normIncoming.totalVideos : prev.totalVideos,
      sortOrder: prev.sortOrder
    };
    if (moveExistingToTop && existingIdx > 0) {
      current.splice(existingIdx, 1);
      current.unshift(merged);
    } else {
      current[existingIdx] = merged;
    }
    return current;
  }
  const created: ListenUpSourceItem = {
    mid: normIncoming.mid,
    name: normIncoming.name,
    face: normIncoming.face,
    sign: normIncoming.sign,
    fans: normIncoming.fans,
    addedAt: normIncoming.addedAt > 0 ? normIncoming.addedAt : safeNow,
    lastPlayedAt: normIncoming.lastPlayedAt,
    totalVideos: normIncoming.totalVideos,
    sortOrder: normIncoming.sortOrder
  };
  current.unshift(created);
  if (current.length > LISTEN_UP_SOURCE_MAX_COUNT) {
    current.splice(LISTEN_UP_SOURCE_MAX_COUNT);
  }
  return current;
}

export function removeListenUpSource(list: ListenUpSourceItem[], mid: number): ListenUpSourceItem[] {
  const current: ListenUpSourceItem[] = normalizeListenUpSources(list as Object);
  if (!Number.isFinite(mid) || mid <= 0) {
    return current;
  }
  const cleanMid: number = Math.floor(mid);
  const out: ListenUpSourceItem[] = [];
  for (let i = 0; i < current.length; i++) {
    if (current[i].mid !== cleanMid) {
      out.push(current[i]);
    }
  }
  return out;
}

export function moveListenUpSource(list: ListenUpSourceItem[], mid: number, delta: number): ListenUpSourceItem[] {
  const current: ListenUpSourceItem[] = normalizeListenUpSources(list as Object);
  if (!Number.isFinite(mid) || mid <= 0 || !Number.isFinite(delta) || delta === 0) {
    return current;
  }
  const cleanMid: number = Math.floor(mid);
  let idx: number = -1;
  for (let i = 0; i < current.length; i++) {
    if (current[i].mid === cleanMid) {
      idx = i;
      break;
    }
  }
  const step: number = delta < 0 ? -1 : 1;
  const target: number = idx + step;
  if (idx < 0 || target < 0 || target >= current.length) {
    return current;
  }
  const tmp: ListenUpSourceItem = current[idx];
  current[idx] = current[target];
  current[target] = tmp;
  return current;
}

export function updateListenUpSourceMetaInList(
  list: ListenUpSourceItem[],
  mid: number,
  totalVideos: number,
  name: string = '',
  face: string = '',
  sortOrder?: ListenUpSourceSortOrder,
  lastPlayedAt: number = 0
): ListenUpSourceItem[] {
  const current: ListenUpSourceItem[] = normalizeListenUpSources(list as Object);
  if (!Number.isFinite(mid) || mid <= 0) {
    return current;
  }
  const cleanMid: number = Math.floor(mid);
  for (let i = 0; i < current.length; i++) {
    if (current[i].mid === cleanMid) {
      const prev: ListenUpSourceItem = current[i];
      current[i] = {
        mid: prev.mid,
        name: name.trim() !== '' ? name.trim().slice(0, 48) : prev.name,
        face: face.trim() !== '' ? face.trim() : prev.face,
        sign: prev.sign,
        fans: prev.fans,
        addedAt: prev.addedAt,
        lastPlayedAt: lastPlayedAt > 0 ? Math.floor(lastPlayedAt) : prev.lastPlayedAt,
        totalVideos: Number.isFinite(totalVideos) && totalVideos > 0 ? Math.floor(totalVideos) : prev.totalVideos,
        sortOrder: sortOrder !== undefined ? normalizeListenUpSourceSortOrder(sortOrder) : prev.sortOrder
      };
      break;
    }
  }
  return current;
}

/**
 * 解析添加 UP 主搜索框输入：
 * - 纯数字（>=1 位、<=16 位）：视为 UID 精确查询；
 * - `UID:12345` / `uid 12345` / `mid=12345`：提取 UID；
 * - `space.bilibili.com/12345` 链接：提取 UID；
 * - 其余非空文本：按 UP 主昵称关键词检索。
 */
export function parseUpSourceSearchInput(raw: string): UpSourceSearchInputParseResult {
  const trimmed: string = typeof raw === 'string' ? raw.trim() : '';
  if (trimmed === '') {
    return { kind: 'empty', uid: 0, keyword: '' };
  }
  const pureDigits: RegExpMatchArray | null = trimmed.match(/^(\d{1,16})$/);
  if (pureDigits !== null) {
    const n: number = Number(pureDigits[1]);
    if (Number.isFinite(n) && n > 0) {
      return { kind: 'uid', uid: Math.floor(n), keyword: trimmed };
    }
  }
  const prefixed: RegExpMatchArray | null = trimmed.match(/^(?:uid|mid)\s*[:：=\s]\s*(\d{1,16})$/i);
  if (prefixed !== null) {
    const n: number = Number(prefixed[1]);
    if (Number.isFinite(n) && n > 0) {
      return { kind: 'uid', uid: Math.floor(n), keyword: prefixed[1] };
    }
  }
  const spaceLink: RegExpMatchArray | null = trimmed.match(/space\.bilibili\.com\/(\d{1,16})(?:[/?#]|$)/i);
  if (spaceLink !== null) {
    const n: number = Number(spaceLink[1]);
    if (Number.isFinite(n) && n > 0) {
      return { kind: 'uid', uid: Math.floor(n), keyword: spaceLink[1] };
    }
  }
  return { kind: 'keyword', uid: 0, keyword: trimmed };
}

/**
 * 合并去重添加弹窗 UP 主候选列表（优先级：UID 精确命中 > 已关注匹配 > 全站搜索匹配）：
 * - 保留更丰富的粉丝数/投稿数与头像信息，同时标明 `isFollowed` 状态。
 */
export function mergeUpSourceCandidates(
  exactUid: ListenUpSourceCandidate | null,
  followedMatches: ListenUpSourceCandidate[],
  globalMatches: ListenUpSourceCandidate[]
): ListenUpSourceCandidate[] {
  const out: ListenUpSourceCandidate[] = [];
  const idxByMid: Map<number, number> = new Map<number, number>();

  const pushOne = (cand: ListenUpSourceCandidate | null): void => {
    if (cand === null || !Number.isFinite(cand.mid) || cand.mid <= 0) {
      return;
    }
    const cleanMid: number = Math.floor(cand.mid);
    const existingIdx: number | undefined = idxByMid.get(cleanMid);
    if (existingIdx !== undefined) {
      const prev: ListenUpSourceCandidate = out[existingIdx];
      out[existingIdx] = {
        mid: cleanMid,
        name: prev.name !== '' ? prev.name : cand.name,
        face: prev.face !== '' ? prev.face : cand.face,
        sign: prev.sign !== '' ? prev.sign : cand.sign,
        fans: prev.fans > 0 ? prev.fans : cand.fans,
        videos: prev.videos > 0 ? prev.videos : cand.videos,
        isFollowed: prev.isFollowed || cand.isFollowed,
        exactMatch: prev.exactMatch || cand.exactMatch
      };
      return;
    }
    idxByMid.set(cleanMid, out.length);
    out.push({
      mid: cleanMid,
      name: cand.name.trim() !== '' ? cand.name.trim() : ('UP ' + String(cleanMid)),
      face: cand.face.trim(),
      sign: cand.sign.trim(),
      fans: cand.fans > 0 ? Math.floor(cand.fans) : 0,
      videos: cand.videos > 0 ? Math.floor(cand.videos) : 0,
      isFollowed: cand.isFollowed,
      exactMatch: cand.exactMatch
    });
  };

  pushOne(exactUid);
  for (let i = 0; i < followedMatches.length; i++) {
    pushOne(followedMatches[i]);
  }
  for (let i = 0; i < globalMatches.length; i++) {
    pushOne(globalMatches[i]);
  }
  return out;
}

export function buildUpSourceAudioTrack(
  card: VideoCardItem,
  upName: string,
  upFace: string,
  sourceTag: string = ''
): AudioTrackItem {
  const isLive: boolean = card.isLive === true || card.roomId > 0;
  const resolvedArtist: string = card.ownerName.trim() !== '' ? card.ownerName.trim() : upName.trim();
  const resolvedFace: string = card.ownerFace.trim() !== '' ? card.ownerFace.trim() : upFace.trim();
  const tag: string = sourceTag.trim() !== ''
    ? sourceTag.trim()
    : (upName.trim() !== '' ? ('来源 · ' + upName.trim()) : 'UP 来源');
  return {
    key: makeUpSourceTrackKey(card.bvid, card.cid, isLive ? card.roomId : 0),
    bvid: card.bvid,
    aid: card.aid,
    cid: card.cid,
    title: card.title,
    artist: resolvedArtist,
    artistMid: card.ownerMid,
    artistFace: resolvedFace,
    cover: card.cover,
    durationSec: card.duration > 0 ? card.duration : 0,
    isLive: isLive,
    roomId: isLive ? card.roomId : 0,
    localFilePath: card.localFilePath !== undefined && card.localFilePath !== '' ? card.localFilePath : undefined,
    sourceTag: tag
  };
}

/**
 * 向现有播放队列追加 UP 主新一页投稿：
 * - 同时按 `bvid` 与 `key` 去重，杜绝分页游标边界偏移导致同一稿件重复入队；
 * - 遵守上限 `maxCap`（默认 500），防止极长投稿列表无限膨胀内存。
 */
export function appendUniqueUpSourceTracks(
  existing: AudioTrackItem[],
  cards: VideoCardItem[],
  upName: string,
  upFace: string,
  sourceTag: string = '',
  maxCap: number = LISTEN_UP_SOURCE_AUTO_QUEUE_CAP
): UpSourceAppendResult {
  const safeCap: number = Math.max(1, Math.floor(maxCap));
  const next: AudioTrackItem[] = existing.slice();
  const seenBvids: Set<string> = new Set<string>();
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < next.length; i++) {
    if (next[i].bvid !== '') {
      seenBvids.add(next[i].bvid);
    }
    if (next[i].key !== '') {
      seenKeys.add(next[i].key);
    }
  }
  let added: number = 0;
  for (let i = 0; i < cards.length; i++) {
    if (next.length >= safeCap) {
      break;
    }
    const card: VideoCardItem = cards[i];
    if (card.bvid === '') {
      continue;
    }
    const track: AudioTrackItem = buildUpSourceAudioTrack(card, upName, upFace, sourceTag);
    if (seenBvids.has(track.bvid) || seenKeys.has(track.key)) {
      continue;
    }
    seenBvids.add(track.bvid);
    seenKeys.add(track.key);
    next.push(track);
    added += 1;
  }
  return {
    queue: next,
    addedCount: added
  };
}

/**
 * 合并多个 UP 主来源的投稿（用于「全部来源连播」）：
 * - 补全缺失的 ownerMid/ownerName/ownerFace；
 * - 按 `bvid` 去重后按发布时间 `pubdate` 降序排列（最新投稿优先连播）。
 */
export function mergeMultiUpSourceCards(batches: MultiUpSourceBatchInput[]): VideoCardItem[] {
  const out: VideoCardItem[] = [];
  const seenBvids: Set<string> = new Set<string>();
  for (let b = 0; b < batches.length; b++) {
    const batch: MultiUpSourceBatchInput = batches[b];
    for (let i = 0; i < batch.cards.length; i++) {
      const c: VideoCardItem = batch.cards[i];
      if (c.bvid === '' || seenBvids.has(c.bvid)) {
        continue;
      }
      seenBvids.add(c.bvid);
      out.push({
        id: 'upsrc_' + String(batch.mid) + '_' + c.bvid,
        bvid: c.bvid,
        aid: c.aid,
        cid: c.cid,
        title: c.title,
        cover: c.cover,
        ownerName: c.ownerName !== '' ? c.ownerName : batch.name,
        ownerMid: c.ownerMid > 0 ? c.ownerMid : batch.mid,
        ownerFace: c.ownerFace !== '' ? c.ownerFace : batch.face,
        viewCount: c.viewCount,
        danmakuCount: c.danmakuCount,
        likeCount: c.likeCount,
        duration: c.duration,
        pubdate: c.pubdate,
        tname: c.tname,
        badgeText: c.badgeText,
        isLive: false,
        roomId: 0,
        progressSec: c.progressSec,
        isChargeOnly: c.isChargeOnly
      });
    }
  }
  out.sort((a: VideoCardItem, b: VideoCardItem) => {
    const pa: number = Number.isFinite(a.pubdate) ? a.pubdate : 0;
    const pb: number = Number.isFinite(b.pubdate) ? b.pubdate : 0;
    if (pb !== pa) {
      return pb - pa;
    }
    return b.aid - a.aid;
  });
  return out;
}

export function normalizeAudioUpSourceCursor(raw: Object | null | undefined): AudioUpSourceCursor | null {
  if (raw === null || raw === undefined || typeof raw !== 'object') {
    return null;
  }
  const rec = raw as Record<string, Object>;
  const mid: number = Math.floor(Number(rec['mid'] ?? 0));
  if (!Number.isFinite(mid) || mid <= 0) {
    return null;
  }
  const name: string = typeof rec['name'] === 'string' && (rec['name'] as string).trim() !== ''
    ? (rec['name'] as string).trim().slice(0, 48)
    : ('UP ' + String(mid));
  const face: string = typeof rec['face'] === 'string' ? (rec['face'] as string).trim() : '';
  const nextPageRaw: number = Math.floor(Number(rec['nextPage'] ?? 2));
  const nextPage: number = Number.isFinite(nextPageRaw) && nextPageRaw >= 1 ? nextPageRaw : 2;
  const lastAidRaw: number = Math.floor(Number(rec['lastAid'] ?? 0));
  const lastAid: number = Number.isFinite(lastAidRaw) && lastAidRaw > 0 ? lastAidRaw : 0;
  const totalRaw: number = Math.floor(Number(rec['totalCount'] ?? 0));
  const totalCount: number = Number.isFinite(totalRaw) && totalRaw > 0 ? totalRaw : 0;
  return {
    mid: mid,
    name: name,
    face: face,
    nextPage: nextPage,
    lastAid: lastAid,
    hasMore: rec['hasMore'] === true,
    totalCount: totalCount
  };
}

export function normalizeAudioUpSourceContinuation(
  raw: Object | null | undefined
): AudioUpSourceContinuation | null {
  if (raw === null || raw === undefined || typeof raw !== 'object') {
    return null;
  }
  const rec = raw as Record<string, Object>;
  const kindRaw: string = typeof rec['kind'] === 'string' ? (rec['kind'] as string) : '';
  if (kindRaw !== 'up_single' && kindRaw !== 'up_multi') {
    return null;
  }
  const order: ListenUpSourceSortOrder = normalizeListenUpSourceSortOrder(
    typeof rec['order'] === 'string' ? (rec['order'] as string) : ''
  );
  if (kindRaw === 'up_single') {
    const mid: number = Math.floor(Number(rec['mid'] ?? 0));
    if (!Number.isFinite(mid) || mid <= 0) {
      return null;
    }
    const upName: string = typeof rec['upName'] === 'string' && (rec['upName'] as string).trim() !== ''
      ? (rec['upName'] as string).trim().slice(0, 48)
      : ('UP ' + String(mid));
    const upFace: string = typeof rec['upFace'] === 'string' ? (rec['upFace'] as string).trim() : '';
    const nextPageRaw: number = Math.floor(Number(rec['nextPage'] ?? 2));
    const nextPage: number = Number.isFinite(nextPageRaw) && nextPageRaw >= 1 ? nextPageRaw : 2;
    const lastAidRaw: number = Math.floor(Number(rec['lastAid'] ?? 0));
    const lastAid: number = Number.isFinite(lastAidRaw) && lastAidRaw > 0 ? lastAidRaw : 0;
    const totalRaw: number = Math.floor(Number(rec['totalCount'] ?? 0));
    const totalCount: number = Number.isFinite(totalRaw) && totalRaw > 0 ? totalRaw : 0;
    return {
      kind: 'up_single',
      mid: mid,
      upName: upName,
      upFace: upFace,
      order: order,
      nextPage: nextPage,
      lastAid: lastAid,
      hasMore: rec['hasMore'] === true,
      totalCount: totalCount
    };
  }
  const rawCursors = rec['multiCursors'];
  const cursors: AudioUpSourceCursor[] = [];
  const seenMids: Set<number> = new Set<number>();
  if (Array.isArray(rawCursors)) {
    for (let i = 0; i < rawCursors.length; i++) {
      const c: AudioUpSourceCursor | null = normalizeAudioUpSourceCursor(rawCursors[i] as Object);
      if (c !== null && !seenMids.has(c.mid)) {
        seenMids.add(c.mid);
        cursors.push(c);
      }
    }
  }
  if (cursors.length === 0) {
    return null;
  }
  let anyMore: boolean = false;
  let totalSum: number = 0;
  for (let i = 0; i < cursors.length; i++) {
    if (cursors[i].hasMore) {
      anyMore = true;
    }
    totalSum += cursors[i].totalCount;
  }
  return {
    kind: 'up_multi',
    mid: 0,
    upName: typeof rec['upName'] === 'string' && (rec['upName'] as string).trim() !== ''
      ? (rec['upName'] as string).trim()
      : (String(cursors.length) + ' 位 UP 主'),
    upFace: '',
    order: LISTEN_UP_SOURCE_SORT_PUBDATE,
    nextPage: 2,
    lastAid: 0,
    hasMore: anyMore,
    totalCount: totalSum,
    multiCursors: cursors
  };
}

export function hasMoreUpSourcePages(cont: AudioUpSourceContinuation | null | undefined): boolean {
  if (cont === null || cont === undefined) {
    return false;
  }
  if (cont.kind === 'up_single') {
    return cont.mid > 0 && cont.hasMore;
  }
  const cursors: AudioUpSourceCursor[] = cont.multiCursors ?? [];
  for (let i = 0; i < cursors.length; i++) {
    if (cursors[i].hasMore && cursors[i].mid > 0) {
      return true;
    }
  }
  return false;
}

/**
 * 判定播放过程中是否应提前静默预拉下一页 UP 主投稿（剩余 `<= 3` 首时触发）：
 * - 单曲循环 / 播完暂停不触发无效后台拉取；
 * - 达到内存队列上限或正在拉取中时不重复发起。
 */
export function shouldPrefetchNextUpSourcePage(
  loopMode: string | undefined | null,
  queueLength: number,
  currentIdx: number,
  cont: AudioUpSourceContinuation | null | undefined,
  inFlight: boolean,
  maxCap: number = LISTEN_UP_SOURCE_AUTO_QUEUE_CAP
): boolean {
  if (inFlight || !hasMoreUpSourcePages(cont)) {
    return false;
  }
  if (!Number.isFinite(queueLength) || !Number.isFinite(currentIdx) || queueLength <= 0 || currentIdx < 0) {
    return false;
  }
  if (queueLength >= maxCap) {
    return false;
  }
  const m: AudioLoopMode = normalizeAudioLoopMode(loopMode);
  if (m === AUDIO_LOOP_MODE_SINGLE || m === AUDIO_LOOP_MODE_PAUSE) {
    return false;
  }
  const remaining: number = queueLength - 1 - Math.floor(currentIdx);
  return remaining <= LISTEN_UP_SOURCE_PREFETCH_REMAINING;
}

/**
 * 判定播完当前页最后一首（或手动点击下一首到达队尾）时，是否应先拉取 UP 主下一页投稿再决定切歌/回绕/停止：
 * - 解决默认「列表循环」在播完第 20 条时直接回绕第 1 条、永远播不到第 21..N 条的核心断链问题；
 * - 单曲循环与「播完暂停」自然完播严格尊重用户意图，不强行续播；
 * - 处于「列表循环 / 顺序播放」到达队尾（或「播完暂停」手动点下一首到队尾）时，先续载下一页。
 */
export function shouldFetchMoreUpSourceOnAdvance(
  loopMode: string | undefined | null,
  queueLength: number,
  currentIdx: number,
  fromAutoComplete: boolean,
  cont: AudioUpSourceContinuation | null | undefined,
  maxCap: number = LISTEN_UP_SOURCE_AUTO_QUEUE_CAP
): boolean {
  if (!hasMoreUpSourcePages(cont)) {
    return false;
  }
  if (!Number.isFinite(queueLength) || !Number.isFinite(currentIdx) || queueLength <= 0) {
    return false;
  }
  if (queueLength >= maxCap) {
    return false;
  }
  const atTail: boolean = Math.floor(currentIdx) >= Math.floor(queueLength) - 1;
  if (!atTail) {
    return false;
  }
  const m: AudioLoopMode = normalizeAudioLoopMode(loopMode);
  if (m === AUDIO_LOOP_MODE_SINGLE) {
    return false;
  }
  if (m === AUDIO_LOOP_MODE_PAUSE) {
    return !fromAutoComplete;
  }
  if (m === AUDIO_LOOP_MODE_LIST || m === AUDIO_LOOP_MODE_ORDER) {
    return true;
  }
  if (m === AUDIO_LOOP_MODE_RANDOM) {
    return false;
  }
  return false;
}

/** 多来源混播轮询选取下一个仍可续载的 UP 游标（优先拉取页码最浅的 UP，保证多来源均衡演进） */
export function pickNextMultiUpSourceCursorIndex(cont: AudioUpSourceContinuation | null | undefined): number {
  if (cont === null || cont === undefined || cont.kind !== 'up_multi') {
    return -1;
  }
  const cursors: AudioUpSourceCursor[] = cont.multiCursors ?? [];
  let bestIdx: number = -1;
  let bestPage: number = Number.MAX_SAFE_INTEGER;
  for (let i = 0; i < cursors.length; i++) {
    if (!cursors[i].hasMore || cursors[i].mid <= 0) {
      continue;
    }
    if (cursors[i].nextPage < bestPage) {
      bestPage = cursors[i].nextPage;
      bestIdx = i;
    }
  }
  return bestIdx;
}

export function applySingleUpSourcePageToContinuation(
  cont: AudioUpSourceContinuation,
  pageRes: UpSourcePageAdvanceMeta,
  addedCount: number
): AudioUpSourceContinuation {
  const prevLastAid: number = cont.lastAid;
  const stalled: boolean = pageRes.ok && addedCount === 0 && pageRes.lastAid === prevLastAid;
  const nextHasMore: boolean = pageRes.ok ? (pageRes.hasMore && !stalled) : cont.hasMore;
  const nextPage: number = pageRes.ok ? (cont.nextPage + 1) : cont.nextPage;
  const nextLastAid: number = pageRes.lastAid > 0 ? pageRes.lastAid : prevLastAid;
  const nextTotal: number = pageRes.totalCount > 0 ? pageRes.totalCount : cont.totalCount;
  return {
    kind: 'up_single',
    mid: cont.mid,
    upName: cont.upName,
    upFace: cont.upFace,
    order: cont.order,
    nextPage: nextPage,
    lastAid: nextLastAid,
    hasMore: nextHasMore,
    totalCount: nextTotal
  };
}

export function applyMultiUpSourcePageToContinuation(
  cont: AudioUpSourceContinuation,
  cursorIdx: number,
  pageRes: UpSourcePageAdvanceMeta,
  addedCount: number
): AudioUpSourceContinuation {
  const srcCursors: AudioUpSourceCursor[] = cont.multiCursors ?? [];
  const nextCursors: AudioUpSourceCursor[] = [];
  for (let i = 0; i < srcCursors.length; i++) {
    const c: AudioUpSourceCursor = srcCursors[i];
    if (i !== cursorIdx) {
      nextCursors.push(c);
      continue;
    }
    const stalled: boolean = pageRes.ok && addedCount === 0 && pageRes.lastAid === c.lastAid;
    nextCursors.push({
      mid: c.mid,
      name: c.name,
      face: c.face,
      nextPage: pageRes.ok ? (c.nextPage + 1) : c.nextPage,
      lastAid: pageRes.lastAid > 0 ? pageRes.lastAid : c.lastAid,
      hasMore: pageRes.ok ? (pageRes.hasMore && !stalled) : false,
      totalCount: pageRes.totalCount > 0 ? pageRes.totalCount : c.totalCount
    });
  }
  let anyMore: boolean = false;
  let totalSum: number = 0;
  for (let i = 0; i < nextCursors.length; i++) {
    if (nextCursors[i].hasMore) {
      anyMore = true;
    }
    totalSum += nextCursors[i].totalCount;
  }
  return {
    kind: 'up_multi',
    mid: 0,
    upName: cont.upName,
    upFace: '',
    order: LISTEN_UP_SOURCE_SORT_PUBDATE,
    nextPage: cont.nextPage,
    lastAid: 0,
    hasMore: anyMore,
    totalCount: totalSum,
    multiCursors: nextCursors
  };
}

export function formatAudioUpSourceLabel(cont: AudioUpSourceContinuation | null | undefined): string {
  if (cont === null || cont === undefined) {
    return '';
  }
  if (cont.kind === 'up_multi') {
    const count: number = (cont.multiCursors ?? []).length;
    return count > 0 ? ('全部来源连播 · ' + String(count) + ' 位 UP 主') : '全部来源连播';
  }
  return cont.upName !== '' ? ('来源连播 · ' + cont.upName) : 'UP 主来源连播';
}

/**
 * 用户显式点击 UP 来源「连播 / 全部连播」时，若当前循环模式为非连播态（播完暂停 / 单曲循环），
 * 自动切为「顺序播放」（顺序连播全部投稿并跨页自动续载），避免用户点完连播却停在首条；
 * 若已处于列表循环 / 顺序播放 / 随机播放，则完全尊重既有模式不做改动。
 */
export function resolveContinuousLoopModeForUpSource(
  currentMode: string | undefined | null,
  ensureContinuous: boolean = true
): AudioLoopMode {
  const norm: AudioLoopMode = normalizeAudioLoopMode(currentMode);
  if (!ensureContinuous) {
    return norm;
  }
  if (norm === AUDIO_LOOP_MODE_PAUSE || norm === AUDIO_LOOP_MODE_SINGLE) {
    return AUDIO_LOOP_MODE_ORDER;
  }
  return norm;
}

export function formatAudioUpSourceQueueStatus(
  loopMode: string | undefined | null,
  loadingMore: boolean
): string {
  if (loadingMore) {
    return '正在续载后续投稿...';
  }
  const norm: AudioLoopMode = normalizeAudioLoopMode(loopMode);
  if (norm === AUDIO_LOOP_MODE_PAUSE) {
    return '当前为播完暂停';
  }
  if (norm === AUDIO_LOOP_MODE_SINGLE) {
    return '当前为单曲循环';
  }
  return '自动续播后续投稿';
}

export function formatListenUpSourceSubtitle(src: ListenUpSourceItem): string {
  const sortText: string = listenUpSourceSortLabel(src.sortOrder);
  if (src.totalVideos > 0) {
    return '共 ' + String(src.totalVideos) + ' 条投稿 · ' + sortText;
  }
  return '按' + sortText + '自动连播';
}

/**
 * 统一计算「听」顶栏 5 项分段胶囊（发现 / 歌单 / 听单 / 电台 / 来源）宽度与横滑阈值：
 * - 保证 5 个双字标签在主流直板机与平板上清晰舒展且不挤占右侧按钮；
 * - 窄屏、小窗或顶栏附加多项自定义入口时自动切入平滑横滑，避免标签被截断。
 */
export function resolveListenTopCapsuleLayout(input: ListenTopCapsuleLayoutInput): ListenTopCapsuleLayout {
  const extraBtns: number = Math.max(0, Math.floor(input.extraBtnCount));
  const rightBtns: number = 1 + (input.audioActive ? 1 : 0) + extraBtns;
  const gap: number = extraBtns >= 2 ? 6 : 8;
  const avail: number = Math.max(
    138,
    Math.floor(input.winWidthVp - input.pagePadVp * 2 - rightBtns * input.btnSizeVp - rightBtns * gap)
  );
  const tabs: number = Math.max(1, Math.floor(input.tabCount));
  const isFiveOrMore: boolean = tabs >= 5;

  let capsuleW: number = avail;
  if (input.topBarWidth === 'fill') {
    capsuleW = input.winWidthVp >= input.mdBreakpointVp ? Math.min(avail, 680) : avail;
  } else if (input.topBarWidth === 'compact') {
    capsuleW = Math.min(avail, isFiveOrMore ? 246 : 212);
  } else if (input.topBarWidth === 'mini') {
    capsuleW = Math.min(avail, isFiveOrMore ? 214 : 182);
  } else {
    capsuleW = Math.min(avail, isFiveOrMore ? 286 : 248);
  }

  const minEqualW: number = isFiveOrMore ? 222 : 176;
  const miniPresetThreshold: number = isFiveOrMore ? 240 : 194;
  const scrollable: boolean = capsuleW < minEqualW;
  const equalWidth: boolean = !scrollable;
  const sizePreset: string = capsuleW < miniPresetThreshold ? 'mini' : input.topBarWidth;
  return {
    capsuleWidthVp: capsuleW,
    scrollable: scrollable,
    equalWidth: equalWidth,
    sizePreset: sizePreset
  };
}
