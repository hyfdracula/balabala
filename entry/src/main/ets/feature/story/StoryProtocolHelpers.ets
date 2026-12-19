import { VideoCardItem } from '../../common/Types';
import { storyNormalizeVideoKey } from './StoryFeedRules';

/**
 * Story 与 App 推荐流协议对齐、双端游标、降级判定、未消费尾部续接与两级去重纯逻辑模块（零 HarmonyOS SDK 依赖，可直接单测）。
 *
 * 对齐开源 B 站客户端（BiliSail / BiliTerminal-RE / BiliFast / BiliPai / cilicili）的官方逆向与实测结论：
 * 1. `/x/v2/feed/index/story` 回传上一批非降级 `track_id -> trackid`、携带 `video_mode=1` / `contain=false` / `request_from` / `open_event` / `cid` 及设备识别头；
 * 2. 精准区分真正 `access_key` 鉴权降级（`mid=0`）与服务端路由临时兜底（`gateway_fallback_*`），杜绝误删有效登录态 `access_key`；
 * 3. `/x/v2/feed/index` 分离刷新上行游标（首卡最大 `idx`）与加载更多下行游标（末卡最小 `idx`），且首页与 Story 回退完全隔离；
 * 4. 无种子 Story 退出时暂存未看尾部队列（最多 40 条、30 分钟 TTL、按账号隔离），短时重进零重复秒续；
 * 5. 首页推荐两级去重把「已看视频」与「仅曝光未点击」彻底分离，杜绝已看视频经 softFallback 回流。
 */

export const STORY_DEGRADED_TRACK_PREFIX: string = 'gateway_fallback_';
export const STORY_CONTINUATION_TTL_MS: number = 30 * 60 * 1000;
export const STORY_CONTINUATION_MAX_ITEMS: number = 40;

export type StoryDegradationKind = 'ok' | 'guest_auth_degraded' | 'router_fallback';

export interface NativeStoryQueryInput {
  displayId: number;
  isInitialPull: boolean;
  anchorAid: number;
  anchorCid: number;
  anchorBvid: string;
  trackId: string;
  accessKey: string;
  statistics: string;
  ps?: number;
}

export interface NativeStoryRelateInput {
  anchorAid: number;
  displayId: number;
  accessKey: string;
  statistics: string;
}

export interface AppFeedCursorState {
  topIdx: number;
  bottomIdx: number;
  started: boolean;
  sessionId: string;
}

export interface AppFeedCursorRequest {
  idx: string;
  pull: string;
  flush: string;
  loginEvent: string;
}

export interface AppFeedIdxBounds {
  firstIdx: number;
  lastIdx: number;
}

export interface StoryContinuationSnapshot {
  items: VideoCardItem[];
  lastTrackId: string;
  lastAnchorAid: number;
}

export interface RcmdPartitionResult<T> {
  fresh: T[];
  reImpression: T[];
  watched: T[];
}

export function isStoryDegradedTrackId(trackId: string): boolean {
  const clean: string = trackId.trim();
  return clean !== '' && clean.indexOf(STORY_DEGRADED_TRACK_PREFIX) === 0;
}

export function sanitizeStoryTrackId(trackId: string): string {
  const clean: string = trackId.trim();
  if (clean === '' || clean.length > 512 || /[\x00-\x1f\x7f]/.test(clean)) {
    return '';
  }
  if (isStoryDegradedTrackId(clean)) {
    return '';
  }
  return clean;
}

/** 从 Story 响应列表提取最后一条有效非降级 `track_id`，用于下一批 `trackid` 路由续接。 */
export function extractStoryBatchTrackId(items: VideoCardItem[]): string {
  for (let i = items.length - 1; i >= 0; i--) {
    const raw: string = items[i].trackId !== undefined ? (items[i].trackId as string) : '';
    const clean: string = sanitizeStoryTrackId(raw);
    if (clean !== '') {
      return clean;
    }
  }
  return '';
}

/** 生成符合 B 站 App 网关规范的随机 `x-bili-trace-id`（`<16hex>:<8hex>:0:0`）。 */
export function buildAppTraceId(): string {
  const hex: string = '0123456789abcdef';
  let p1: string = '';
  for (let i = 0; i < 16; i++) {
    p1 += hex.charAt(Math.floor(Math.random() * 16));
  }
  let p2: string = '';
  for (let i = 0; i < 8; i++) {
    p2 += hex.charAt(Math.floor(Math.random() * 16));
  }
  return p1 + ':' + p2 + ':0:0';
}

/** 构造官方 App 设备识别头 `display-id`（`<buvid>-<unix_sec>`）。 */
export function buildAppDisplayIdHeader(buvid: string, nowSec: number = Math.floor(Date.now() / 1000)): string {
  const cleanBuvid: string = buvid.trim();
  if (cleanBuvid === '') {
    return '';
  }
  const safeSec: number = Number.isFinite(nowSec) && nowSec > 0 ? Math.floor(nowSec) : 1;
  return cleanBuvid + '-' + String(safeSec);
}

/**
 * 构造原生 `/x/v2/feed/index/story` 查询参数（待签名基础参数表）：
 * - 首批 `pull='1'`、续批 `pull='0'`（永不传 `'true'`/`'false'`）；
 * - 携带 `video_mode='1'`、`contain='false'`、`request_from`、`voice_balance='1'`；
 * - 首批附带标准场景 `open_event='cold'` 与 `from` / `spmid`；
 * - 回传上一批有效非降级 `trackid`（跳过 `gateway_fallback_*`）维持服务端推荐路由链。
 */
export function buildNativeStoryQueryParams(input: NativeStoryQueryInput): Record<string, string> {
  const safeDisplayId: number = Number.isFinite(input.displayId) && input.displayId > 0
    ? Math.floor(input.displayId)
    : 1;
  const initPull: boolean = input.isInitialPull || safeDisplayId <= 1;
  const hasAnchor: boolean = Number.isFinite(input.anchorAid) && input.anchorAid > 0;
  const safePs: number = (input.ps !== undefined && Number.isFinite(input.ps) && input.ps > 0)
    ? Math.floor(input.ps)
    : 10;

  const params: Record<string, string> = {
    'bvid': hasAnchor ? input.anchorBvid.trim() : '',
    'c_locale': 'zh_CN',
    'channel': 'master',
    'contain': 'false',
    'device': 'phone',
    'disable_rcmd': '0',
    'display_id': String(safeDisplayId),
    'fnval': '976',
    'fnver': '0',
    'force_host': '2',
    'fourk': '1',
    'network': 'wifi',
    'player_net': '1',
    'ps': String(safePs),
    'pull': initPull ? '1' : '0',
    'qn': '80',
    'recsys_mode': '0',
    'request_from': hasAnchor ? '1' : '0',
    's_locale': 'zh_CN',
    'statistics': input.statistics,
    'video_mode': '1',
    'voice_balance': '1'
  };

  if (initPull) {
    params['open_event'] = 'cold';
    if (hasAnchor) {
      params['from'] = '7';
      params['from_spmid'] = 'tm.recommend.0.0';
      params['spmid'] = 'main.ugc-video-detail-vertical.0.0';
    } else {
      params['from'] = '6';
      params['spmid'] = 'main.switch-mode.story.0';
    }
  }

  if (hasAnchor) {
    params['aid'] = String(Math.floor(input.anchorAid));
    if (Number.isFinite(input.anchorCid) && input.anchorCid > 0) {
      params['cid'] = String(Math.floor(input.anchorCid));
    }
  }

  const safeTrackId: string = sanitizeStoryTrackId(input.trackId);
  if (safeTrackId !== '') {
    params['trackid'] = safeTrackId;
  }

  const cleanAk: string = input.accessKey.trim();
  if (cleanAk !== '') {
    params['access_key'] = cleanAk;
  }

  return params;
}

/** 构造原生竖屏相关续播 `/x/v2/feed/index/relate/story` 查询参数（单批最多 20 条原生竖屏视频）。 */
export function buildNativeStoryRelateParams(input: NativeStoryRelateInput): Record<string, string> {
  const safeDisplayId: number = Number.isFinite(input.displayId) && input.displayId > 0
    ? Math.floor(input.displayId)
    : 1;
  const params: Record<string, string> = {
    'aid': String(Math.floor(input.anchorAid)),
    'c_locale': 'zh_CN',
    'channel': 'master',
    'device': 'phone',
    'display_id': String(safeDisplayId),
    'fnval': '976',
    'fnver': '0',
    'force_host': '2',
    'fourk': '1',
    'network': 'wifi',
    'player_net': '1',
    'pull': '1',
    'qn': '80',
    's_locale': 'zh_CN',
    'statistics': input.statistics,
    'video_mode': '1',
    'voice_balance': '1'
  };
  const cleanAk: string = input.accessKey.trim();
  if (cleanAk !== '') {
    params['access_key'] = cleanAk;
  }
  return params;
}

/**
 * 精准分类原生 Story / App 推荐响应的降级类型：
 * - `guest_auth_degraded`：响应 URI 中显式出现 `mid=0` 且无任何匹配当前账号 `expectedMid` 的条目（证明 `access_key` 已被服务端拒认）；
 * - `router_fallback`：无 `mid=0` 鉴权失效证据，但全部 `track_id` 落入 `gateway_fallback_*`（服务端临时路由降级，严禁因此作废有效 `access_key`）；
 * - `ok`：正常个性化响应。
 */
export function classifyStoryResponseDegradation(
  raw: Record<string, Object> | null,
  expectedMid: number
): StoryDegradationKind {
  if (expectedMid <= 0 || raw === null) {
    return 'ok';
  }
  const dataVal: Object | undefined = raw['data'];
  if (dataVal === undefined || dataVal === null || typeof dataVal !== 'object' || Array.isArray(dataVal)) {
    return 'ok';
  }
  const data: Record<string, Object> = dataVal as Record<string, Object>;
  const list: Object | undefined = data['items'];
  if (!Array.isArray(list) || list.length === 0) {
    return 'ok';
  }
  let zeroMidCount: number = 0;
  let matchedMidCount: number = 0;
  let trackCount: number = 0;
  let fallbackTrackCount: number = 0;
  for (let i = 0; i < list.length; i++) {
    const rawItem: Object | undefined = list[i] as Object | undefined;
    if (rawItem === undefined || rawItem === null || typeof rawItem !== 'object' || Array.isArray(rawItem)) {
      continue;
    }
    const obj: Record<string, Object> = rawItem as Record<string, Object>;
    const uriVal: Object | undefined = obj['uri'];
    const uriStr: string = (uriVal !== undefined && uriVal !== null) ? String(uriVal) : '';
    if (uriStr !== '') {
      const midRe: RegExp = /(?:^|[?&;]|%26|%3F|u0026)mid(?:%3D|=)(\d+)/gi;
      let itemMatchedExpected: boolean = false;
      let itemSawZero: boolean = false;
      let m: RegExpExecArray | null = midRe.exec(uriStr);
      while (m !== null) {
        const uMid: number = Number(m[1]);
        if (uMid === expectedMid) {
          itemMatchedExpected = true;
          break;
        } else if (uMid === 0) {
          itemSawZero = true;
        }
        m = midRe.exec(uriStr);
      }
      if (itemMatchedExpected) {
        matchedMidCount += 1;
      } else if (itemSawZero) {
        zeroMidCount += 1;
      }
    }
    const trVal: Object | undefined = obj['track_id'];
    const tr: string = (trVal !== undefined && trVal !== null) ? String(trVal).trim() : '';
    if (tr !== '') {
      trackCount += 1;
      if (isStoryDegradedTrackId(tr)) {
        fallbackTrackCount += 1;
      }
    }
  }
  if (zeroMidCount > 0 && matchedMidCount === 0) {
    return 'guest_auth_degraded';
  }
  if (trackCount > 0 && fallbackTrackCount === trackCount) {
    return 'router_fallback';
  }
  return 'ok';
}

export function createAppFeedCursor(sessionId: string = ''): AppFeedCursorState {
  return {
    topIdx: 0,
    bottomIdx: 0,
    started: false,
    sessionId: sessionId
  };
}

/**
 * 在任何广告/类型/用户过滤之前提取 App 推荐响应的首末正整型 `idx` 锚点：
 * B 站 `/x/v2/feed/index` 响应按降序排列（首卡最大 `idx` 供下拉刷新上行推进，末卡最小 `idx` 供加载更多下行推进）。
 */
export function extractAppFeedIdxBounds(rawList: Object[]): AppFeedIdxBounds {
  let firstIdx: number = 0;
  let lastIdx: number = 0;
  for (let i = 0; i < rawList.length; i++) {
    const rawItem: Object | undefined = rawList[i];
    if (rawItem === undefined || rawItem === null || typeof rawItem !== 'object' || Array.isArray(rawItem)) {
      continue;
    }
    const rec: Record<string, Object> = rawItem as Record<string, Object>;
    const rawIdx: Object | undefined = rec['idx'];
    const idxNum: number = typeof rawIdx === 'number'
      ? rawIdx
      : (typeof rawIdx === 'string' ? Number(rawIdx) : 0);
    if (Number.isFinite(idxNum) && idxNum > 0) {
      const cleanIdx: number = Math.floor(idxNum);
      if (firstIdx <= 0) {
        firstIdx = cleanIdx;
      } else if (cleanIdx > firstIdx) {
        firstIdx = cleanIdx;
      }
      if (lastIdx <= 0 || cleanIdx < lastIdx) {
        lastIdx = cleanIdx;
      }
    }
  }
  return { firstIdx: firstIdx, lastIdx: lastIdx };
}

/** 按官方 Android PegasusViewModel 规则生成本次 `/x/v2/feed/index` 请求游标。 */
export function resolveAppFeedRequestCursor(cursor: AppFeedCursorState, isRefresh: boolean): AppFeedCursorRequest {
  const isColdStart: boolean = cursor.topIdx <= 0 && cursor.bottomIdx <= 0;
  const pullUpward: boolean = isColdStart || isRefresh;
  const flushVal: string = isColdStart ? '0' : (isRefresh ? '6' : '8');
  let reqIdx: number = 0;
  if (!isColdStart) {
    if (isRefresh) {
      reqIdx = cursor.topIdx > 0 ? cursor.topIdx : cursor.bottomIdx;
    } else {
      reqIdx = cursor.bottomIdx > 0 ? cursor.bottomIdx : cursor.topIdx;
    }
  }
  return {
    idx: String(reqIdx),
    pull: pullUpward ? 'true' : 'false',
    flush: flushVal,
    loginEvent: cursor.started ? '2' : '1'
  };
}

/** 响应成功后更新双向游标（刷新推进 `topIdx`，加载更多推进 `bottomIdx`，冷启同时初始化双端）。 */
export function advanceAppFeedCursor(
  cursor: AppFeedCursorState,
  bounds: AppFeedIdxBounds,
  isRefresh: boolean,
  hasOutputItems: boolean
): void {
  const wasCold: boolean = cursor.topIdx <= 0 && cursor.bottomIdx <= 0;
  if (bounds.firstIdx > 0) {
    if (wasCold || isRefresh || cursor.topIdx <= 0) {
      cursor.topIdx = Math.max(cursor.topIdx, bounds.firstIdx);
    }
  }
  if (bounds.lastIdx > 0) {
    if (wasCold || !isRefresh || cursor.bottomIdx <= 0) {
      cursor.bottomIdx = cursor.bottomIdx <= 0 ? bounds.lastIdx : Math.min(cursor.bottomIdx, bounds.lastIdx);
    }
  }
  if (hasOutputItems) {
    cursor.started = true;
  }
}

/**
 * 首页推荐两级去重分桶（纯函数）：
 * - 严格跳过 `excludeKeys`（当前列表已有）与批内重复；
 * - 命中 `watchedKeys`（已真实观看：30 天独立已看表 + 本地历史 + 本地断点 + 云端历史 + Story 已划过）进入 `watched`；
 * - 仅命中 `impressionKeys`（近期首页滑过未点开曝光）进入 `reImpression`；
 * - 其余为 `fresh`（全新未看且近期未曝光）。
 */
export function partitionRcmdCandidates<T>(
  candidates: T[],
  keyOf: (item: T) => string,
  excludeKeys: Set<string> | undefined,
  watchedKeys: Set<string>,
  impressionKeys: Set<string>,
  alreadyFreshKeys: Set<string>,
  alreadyReImpKeys: Set<string>,
  alreadyWatchedKeys: Set<string>
): RcmdPartitionResult<T> {
  const fresh: T[] = [];
  const reImpression: T[] = [];
  const watched: T[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const it: T = candidates[i];
    const k: string = storyNormalizeVideoKey(keyOf(it));
    if (k === '' || alreadyFreshKeys.has(k) || (excludeKeys !== undefined && excludeKeys.has(k))) {
      continue;
    }
    if (watchedKeys.has(k)) {
      if (!alreadyWatchedKeys.has(k)) {
        alreadyWatchedKeys.add(k);
        watched.push(it);
      }
      continue;
    }
    if (impressionKeys.has(k)) {
      if (!alreadyReImpKeys.has(k)) {
        alreadyReImpKeys.add(k);
        reImpression.push(it);
      }
      continue;
    }
    alreadyFreshKeys.add(k);
    fresh.push(it);
  }
  return { fresh: fresh, reImpression: reImpression, watched: watched };
}

/**
 * 首页推荐候选不足时的回补策略：
 * - 优先从「仅曝光未点击（reImpression）」按最早曝光优先补齐至 `capCount`；
 * - 绝不把「已看过（watched）」混入已有新鲜/未点曝光条目的列表；
 * - 仅当 `collected` 与 `reImpression` 均彻底为空（0 条，否则白屏）时，才按最早观看优先释放至多 `emergencyCap` 条防白屏。
 */
export function selectRcmdBackfill<T>(
  currentCount: number,
  minNeeded: number,
  capCount: number,
  reImpression: T[],
  watched: T[],
  keyOf: (item: T) => string,
  alreadyKeys: Set<string>,
  tsOf: (key: string) => number,
  emergencyCap: number = 6
): T[] {
  const picked: T[] = [];
  if (currentCount < minNeeded && reImpression.length > 0) {
    const sortedImp: T[] = reImpression.slice();
    sortedImp.sort((a: T, b: T) => {
      return tsOf(storyNormalizeVideoKey(keyOf(a))) - tsOf(storyNormalizeVideoKey(keyOf(b)));
    });
    for (let i = 0; i < sortedImp.length && (currentCount + picked.length) < capCount; i++) {
      const it: T = sortedImp[i];
      const k: string = storyNormalizeVideoKey(keyOf(it));
      if (k !== '' && !alreadyKeys.has(k)) {
        alreadyKeys.add(k);
        picked.push(it);
      }
    }
  }
  if (currentCount === 0 && picked.length === 0 && watched.length > 0) {
    const sortedWatched: T[] = watched.slice();
    sortedWatched.sort((a: T, b: T) => {
      return tsOf(storyNormalizeVideoKey(keyOf(a))) - tsOf(storyNormalizeVideoKey(keyOf(b)));
    });
    const limit: number = Math.min(capCount, Math.max(1, emergencyCap));
    for (let i = 0; i < sortedWatched.length && picked.length < limit; i++) {
      const it: T = sortedWatched[i];
      const k: string = storyNormalizeVideoKey(keyOf(it));
      if (k !== '' && !alreadyKeys.has(k)) {
        alreadyKeys.add(k);
        picked.push(it);
      }
    }
  }
  return picked;
}

/**
 * 进程内、按账号隔离的 Story 未消费尾部续接仓库（借鉴 BiliPai `StoryContinuationStore`）：
 * - 退出无种子 Story 页时保存 `furthestVisitedIndex + 1` 之后尚未看过的尾部条目（至多 40 条，30 分钟有效）；
 * - 短时重进无种子 Story 时取出并实时过滤掉期间在其他页看过/拉黑/不感兴趣的视频，做到 0 重复秒续；
 * - 显式从某视频卡片进入的 Story 会话绝不消费或覆写根流续接仓库。
 */
export class StoryContinuationStore {
  static readonly shared: StoryContinuationStore = new StoryContinuationStore();

  private accountKey: string = '';
  private savedAtMs: number = 0;
  private snapshot: StoryContinuationSnapshot | null = null;

  save(
    accountKey: string,
    items: VideoCardItem[],
    furthestVisitedIndex: number,
    lastTrackId: string,
    lastAnchorAid: number,
    nowMs: number = Date.now()
  ): void {
    const cleanAcc: string = accountKey.trim();
    if (cleanAcc === '') {
      return;
    }
    const startIdx: number = Math.max(0, Math.floor(furthestVisitedIndex) + 1);
    if (startIdx >= items.length) {
      if (this.accountKey === cleanAcc) {
        this.snapshot = null;
        this.savedAtMs = 0;
      }
      return;
    }
    const tail: VideoCardItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = startIdx; i < items.length && tail.length < STORY_CONTINUATION_MAX_ITEMS; i++) {
      const it: VideoCardItem = items[i];
      const k: string = storyNormalizeVideoKey(it.bvid !== '' ? it.bvid : (it.aid > 0 ? ('aid_' + String(it.aid)) : it.id));
      if (k === '' || seen.has(k)) {
        continue;
      }
      seen.add(k);
      tail.push(it);
    }
    if (tail.length === 0) {
      if (this.accountKey === cleanAcc) {
        this.snapshot = null;
        this.savedAtMs = 0;
      }
      return;
    }
    this.accountKey = cleanAcc;
    this.savedAtMs = nowMs;
    this.snapshot = {
      items: tail,
      lastTrackId: sanitizeStoryTrackId(lastTrackId),
      lastAnchorAid: Number.isFinite(lastAnchorAid) && lastAnchorAid > 0 ? Math.floor(lastAnchorAid) : 0
    };
  }

  claim(
    accountKey: string,
    isExcluded: (item: VideoCardItem) => boolean,
    nowMs: number = Date.now()
  ): StoryContinuationSnapshot | null {
    const cleanAcc: string = accountKey.trim();
    const cur: StoryContinuationSnapshot | null = this.snapshot;
    const prevAcc: string = this.accountKey;
    const prevAt: number = this.savedAtMs;
    this.snapshot = null;
    this.savedAtMs = 0;
    if (cur === null || cleanAcc === '' || prevAcc !== cleanAcc) {
      return null;
    }
    if (nowMs < prevAt || (nowMs - prevAt) > STORY_CONTINUATION_TTL_MS) {
      return null;
    }
    const kept: VideoCardItem[] = [];
    for (let i = 0; i < cur.items.length; i++) {
      if (!isExcluded(cur.items[i])) {
        kept.push(cur.items[i]);
      }
    }
    if (kept.length === 0) {
      return null;
    }
    return {
      items: kept,
      lastTrackId: cur.lastTrackId,
      lastAnchorAid: cur.lastAnchorAid
    };
  }

  clear(): void {
    this.accountKey = '';
    this.savedAtMs = 0;
    this.snapshot = null;
  }
}
