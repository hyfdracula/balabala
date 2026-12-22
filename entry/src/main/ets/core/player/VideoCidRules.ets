import { VideoDetailModel } from '../../common/Types';

/**
 * 权威视频 CID 校验与失效自愈纯逻辑（零 HarmonyOS SDK 依赖，可单测）：
 * - 当推荐流 / 搜索 / 动态 / 历史 / 收藏卡片携带的快照 `cid` 因 UP 主重新投稿换源（常见于合集稿件批量修订）而失效时，
 *   `/x/player/wbi/playurl` 会返回 `code=-404（啥都木有）`，但 `/x/web-interface/view` 会返回最新权威 `detail.cid` 与 `detail.pages`；
 * - 本模块统一完成「候选取证 -> 多分 P 保护 -> 失效改判 -> 已知失效映射缓存」四步闭环，供播放页、Story、音频台、小窗与离线缓存复用。
 */
export interface VideoCidResolution {
  cid: number;
  replacedStaleCid: boolean;
}

const DEFAULT_STALE_CID_CACHE_LIMIT: number = 64;

function normalizePositiveInt(v: number): number {
  if (!Number.isFinite(v) || v <= 0) {
    return 0;
  }
  return Math.floor(v);
}

function resolveDetailPrimaryCid(detail: VideoDetailModel): number {
  const direct: number = normalizePositiveInt(detail.cid);
  if (direct > 0) {
    return direct;
  }
  if (detail.pages.length > 0) {
    const firstPageCid: number = normalizePositiveInt(detail.pages[0].cid);
    if (firstPageCid > 0) {
      return firstPageCid;
    }
  }
  if (detail.isBangumi === true && detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 0) {
    const firstEpCid: number = normalizePositiveInt(detail.seasonEpisodes[0].cid);
    if (firstEpCid > 0) {
      return firstEpCid;
    }
  }
  return 0;
}

function resolveDesiredPageCid(detail: VideoDetailModel, desiredPageIndex: number): number {
  const wantPage: number = normalizePositiveInt(desiredPageIndex);
  if (wantPage <= 1 || detail.pages.length === 0) {
    return 0;
  }
  for (let i = 0; i < detail.pages.length; i++) {
    if (detail.pages[i].page === wantPage) {
      const matched: number = normalizePositiveInt(detail.pages[i].cid);
      if (matched > 0) {
        return matched;
      }
    }
  }
  if (wantPage >= 1 && wantPage <= detail.pages.length) {
    return normalizePositiveInt(detail.pages[wantPage - 1].cid);
  }
  return 0;
}

function detailContainsCid(detail: VideoDetailModel, cid: number): boolean {
  if (cid <= 0) {
    return false;
  }
  if (detail.pages.length > 0) {
    for (let i = 0; i < detail.pages.length; i++) {
      if (normalizePositiveInt(detail.pages[i].cid) === cid) {
        return true;
      }
    }
  }
  if (detail.isBangumi === true && detail.seasonEpisodes !== undefined) {
    for (let i = 0; i < detail.seasonEpisodes.length; i++) {
      if (normalizePositiveInt(detail.seasonEpisodes[i].cid) === cid) {
        return true;
      }
    }
  }
  return normalizePositiveInt(detail.cid) === cid;
}

/**
 * 以 `/x/web-interface/view` 返回的 `VideoDetailModel` 为单一事实源，核验并解析当前稿件权威 `cid`：
 * 1. 若 `candidateCid` 命中 `detail.pages`（或番剧 `seasonEpisodes`）任一有效分 P，则完整保留（绝不破坏多分 P 播放 P2/P3）；
 * 2. 若 `candidateCid > 0` 但未命中当前稿件任何有效分 P 且与 `detail.cid` 不一致，则判定为换源失效旧 `cid`，
 *    自动纠偏至目标分 P 或 `detail.cid`，并标记 `replacedStaleCid = true`；
 * 3. 若 `candidateCid <= 0`，优先按 `desiredPageIndex` 匹配分 P，否则回退 `detail.cid`。
 */
export function resolveAuthoritativeVideoCid(
  detail: VideoDetailModel | null,
  candidateCid: number,
  desiredPageIndex: number = 0
): VideoCidResolution {
  const safeCandidate: number = normalizePositiveInt(candidateCid);
  if (detail === null) {
    return { cid: safeCandidate, replacedStaleCid: false };
  }
  const primaryCid: number = resolveDetailPrimaryCid(detail);
  const pageCid: number = resolveDesiredPageCid(detail, desiredPageIndex);
  if (safeCandidate <= 0) {
    const picked: number = pageCid > 0 ? pageCid : primaryCid;
    return { cid: picked, replacedStaleCid: false };
  }
  if (detailContainsCid(detail, safeCandidate)) {
    return { cid: safeCandidate, replacedStaleCid: false };
  }
  const authoritative: number = pageCid > 0 ? pageCid : primaryCid;
  if (authoritative > 0) {
    return {
      cid: authoritative,
      replacedStaleCid: authoritative !== safeCandidate
    };
  }
  return { cid: safeCandidate, replacedStaleCid: false };
}

/**
 * 判定首轮拉流失败后是否应立即改用权威 `cid` 重试播放地址请求：
 * - 仅当权威 `cid` 有效且与刚才失败的 `attemptedCid` 不同（且确实发生了缺失补全或失效纠偏）时返回 `true`，
 *   避免对真正下架/无权限稿件用同一个 `cid` 重复发无意义的 `-404` 请求。
 */
export function shouldRetryStreamWithAuthoritativeCid(
  attemptedCid: number,
  resolved: VideoCidResolution
): boolean {
  const safeAttempted: number = normalizePositiveInt(attemptedCid);
  const safeResolved: number = normalizePositiveInt(resolved.cid);
  if (safeResolved <= 0 || safeResolved === safeAttempted) {
    return false;
  }
  return safeAttempted <= 0 || resolved.replacedStaleCid;
}

/**
 * 已知失效 `(bvid, staleCid) -> freshCid` 有界 LRU 映射表：
 * - 仅按 `(bvid, staleCid)` 精确键重定向，绝不影响同一稿件其他有效分 P 的 `cid`；
 * - 用户返回首页推荐流再次触碰或点击同一张旧缓存卡片时，预热、播放页与离线缓存直接命中新 `cid`，零重复 `-404`。
 */
export class StaleCidRedirectCache {
  private readonly maxEntries: number;
  private readonly map: Map<string, number> = new Map<string, number>();
  private readonly order: string[] = [];

  constructor(maxEntries: number = DEFAULT_STALE_CID_CACHE_LIMIT) {
    this.maxEntries = Number.isFinite(maxEntries) && maxEntries >= 4
      ? Math.floor(maxEntries)
      : DEFAULT_STALE_CID_CACHE_LIMIT;
  }

  private makeKey(bvid: string, staleCid: number): string {
    return bvid.trim() + '_' + String(staleCid);
  }

  record(bvid: string, staleCid: number, freshCid: number): void {
    const cleanBv: string = bvid.trim();
    const safeStale: number = normalizePositiveInt(staleCid);
    const safeFresh: number = normalizePositiveInt(freshCid);
    if (cleanBv === '' || safeStale <= 0 || safeFresh <= 0 || safeStale === safeFresh) {
      return;
    }
    const key: string = this.makeKey(cleanBv, safeStale);
    this.map.set(key, safeFresh);
    const oldIdx: number = this.order.indexOf(key);
    if (oldIdx >= 0) {
      this.order.splice(oldIdx, 1);
    }
    this.order.push(key);
    while (this.order.length > this.maxEntries) {
      const oldest: string | undefined = this.order.shift();
      if (oldest !== undefined && oldest !== key) {
        this.map.delete(oldest);
      }
    }
  }

  resolve(bvid: string, cid: number): number {
    const safeCid: number = normalizePositiveInt(cid);
    const cleanBv: string = bvid.trim();
    if (cleanBv === '' || safeCid <= 0) {
      return safeCid;
    }
    const hit: number | undefined = this.map.get(this.makeKey(cleanBv, safeCid));
    return hit !== undefined && hit > 0 ? hit : safeCid;
  }

  clear(): void {
    this.map.clear();
    this.order.length = 0;
  }

  size(): number {
    return this.map.size;
  }
}
