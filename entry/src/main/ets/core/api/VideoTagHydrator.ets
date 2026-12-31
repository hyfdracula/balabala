import { DiagLog } from '../../common/DiagLog';
import { VideoCardItem } from '../../common/Types';
import {
  filterNeedsVideoTagHydration,
  normalizeVideoTagStrings,
  parseVideoTagNamesFromApi,
  videoTagCacheKey
} from '../filter/HomeFilterTagRules';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { HomeFilterConfig, PrefsStore } from '../storage/PrefsStore';

interface CachedVideoTags {
  tags: string[];
  expireAt: number;
}

const VIDEO_TAG_CACHE_TTL_MS: number = 6 * 60 * 60 * 1000;
const VIDEO_TAG_CACHE_MAX_ENTRIES: number = 800;
const VIDEO_TAG_REQUEST_BACKOFF_MS: number = 60 * 1000;
const VIDEO_TAG_HYDRATE_CONCURRENCY: number = 6;
const VIDEO_TAG_HYDRATE_MAX_ITEMS: number = 24;

/**
 * 首页筛选「按视频标签筛选」按需标签补全器：
 * - 仅当配置了 `onlyTags` / `blockedTags` 且作用于首页推荐流时才发请求，未配置时零额外网络开销；
 * - 复用 B 站 `/x/tag/archive/tags` 单视频标签接口，带内存 TTL 缓存、并发合流与 412/429 退避；
 * - 单次补全严格有界（并发 6、最多 24 条、总等待上限 1800ms），超时/失败保持 `tags === undefined` 由过滤器放行，
 *   绝不因标签接口波动导致首页白屏；成功结果写回卡片并随推荐池/冷启动快照持久化。
 */
export class VideoTagHydrator {
  private static cache: Map<string, CachedVideoTags> = new Map<string, CachedVideoTags>();
  private static inflight: Map<string, Promise<string[] | null>> = new Map<string, Promise<string[] | null>>();
  private static backoffUntilMs: number = 0;

  private static cacheGet(key: string): string[] | null {
    const entry: CachedVideoTags | undefined = VideoTagHydrator.cache.get(key);
    if (entry === undefined) {
      return null;
    }
    if (entry.expireAt <= Date.now()) {
      VideoTagHydrator.cache.delete(key);
      return null;
    }
    return entry.tags.slice();
  }

  private static cachePut(key: string, tags: string[]): void {
    if (key === '') {
      return;
    }
    if (VideoTagHydrator.cache.size >= VIDEO_TAG_CACHE_MAX_ENTRIES &&
      !VideoTagHydrator.cache.has(key)) {
      VideoTagHydrator.cache.clear();
    }
    VideoTagHydrator.cache.set(key, {
      tags: tags.slice(),
      expireAt: Date.now() + VIDEO_TAG_CACHE_TTL_MS
    });
  }

  /** 将已有卡片标签回填内存缓存，并为缺失标签的卡片命中缓存补齐（同步零等待） */
  static applyCachedTags(items: VideoCardItem[]): number {
    let hitCount: number = 0;
    for (let i = 0; i < items.length; i++) {
      const item: VideoCardItem = items[i];
      const key: string = videoTagCacheKey(item.bvid, item.aid);
      if (Array.isArray(item.tags)) {
        const normalized: string[] = normalizeVideoTagStrings(item.tags as Object);
        item.tags = normalized;
        if (key !== '') {
          VideoTagHydrator.cachePut(key, normalized);
        }
        continue;
      }
      if (key === '') {
        continue;
      }
      const cached: string[] | null = VideoTagHydrator.cacheGet(key);
      if (cached !== null) {
        item.tags = cached;
        hitCount += 1;
      }
    }
    return hitCount;
  }

  private static fetchRemoteTags(bvid: string, aid: number, key: string): Promise<string[] | null> {
    const existing: Promise<string[] | null> | undefined = VideoTagHydrator.inflight.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = Number.isFinite(aid) && aid > 0 ? Math.floor(aid) : 0;
    if (cleanBv === '' && cleanAid <= 0) {
      return Promise.resolve(null);
    }
    const requestTask: Promise<string[] | null> = (async (): Promise<string[] | null> => {
      try {
        const params: Record<string, string> = cleanBv !== ''
          ? { 'bvid': cleanBv }
          : { 'aid': String(cleanAid) };
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/tag/archive/tags',
          params
        );
        if (!res.ok || res.raw === null) {
          if (res.statusCode === 412 || res.statusCode === 429 ||
            res.code === -352 || res.code === -412) {
            VideoTagHydrator.backoffUntilMs = Date.now() + VIDEO_TAG_REQUEST_BACKOFF_MS;
            DiagLog.record(
              'RCMD',
              'tag_hydrate_backoff status=' + String(res.statusCode) + ' code=' + String(res.code)
            );
          }
          return null;
        }
        const rawCode: Object | undefined = res.raw['code'];
        const codeNum: number = typeof rawCode === 'number' ? (rawCode as number) : Number(rawCode ?? 0);
        if (Number.isFinite(codeNum) && codeNum !== 0) {
          return null;
        }
        const tags: string[] = parseVideoTagNamesFromApi(res.raw['data']);
        VideoTagHydrator.cachePut(key, tags);
        return tags;
      } catch (_e) {
        return null;
      } finally {
        VideoTagHydrator.inflight.delete(key);
      }
    })();
    VideoTagHydrator.inflight.set(key, requestTask);
    return requestTask;
  }

  private static async hydrateOne(item: VideoCardItem): Promise<void> {
    const key: string = videoTagCacheKey(item.bvid, item.aid);
    if (key === '') {
      return;
    }
    const cached: string[] | null = VideoTagHydrator.cacheGet(key);
    if (cached !== null) {
      item.tags = cached;
      return;
    }
    if (Date.now() < VideoTagHydrator.backoffUntilMs) {
      return;
    }
    const tags: string[] | null = await VideoTagHydrator.fetchRemoteTags(item.bvid, item.aid, key);
    if (tags !== null) {
      item.tags = tags.slice();
    }
  }

  private static async hydrateBatch(items: VideoCardItem[]): Promise<void> {
    for (let off = 0; off < items.length; off += VIDEO_TAG_HYDRATE_CONCURRENCY) {
      if (Date.now() < VideoTagHydrator.backoffUntilMs) {
        break;
      }
      const chunk: VideoCardItem[] = items.slice(off, off + VIDEO_TAG_HYDRATE_CONCURRENCY);
      const tasks: Array<Promise<void>> = [];
      for (let i = 0; i < chunk.length; i++) {
        tasks.push(VideoTagHydrator.hydrateOne(chunk[i]));
      }
      await Promise.all(tasks);
    }
  }

  /**
   * 按当前配置为首页推荐卡片补全缺失的视频标签：
   * 仅当启用标签规则时触发，等待上限内尽可能写回卡片，超时后后台补全结果仍会进入内存缓存供后续复用。
   */
  static async hydrateForFilter(items: VideoCardItem[], scope: string, maxWaitMs: number = 1800): Promise<void> {
    if (items.length === 0) {
      return;
    }
    const hf: HomeFilterConfig = PrefsStore.settings().homeFilter;
    if (!filterNeedsVideoTagHydration(hf.enabled, hf.onlyTags, hf.blockedTags, scope)) {
      return;
    }
    const cachedHits: number = VideoTagHydrator.applyCachedTags(items);
    const targets: VideoCardItem[] = [];
    for (let i = 0; i < items.length && targets.length < VIDEO_TAG_HYDRATE_MAX_ITEMS; i++) {
      const item: VideoCardItem = items[i];
      if (item.isLive || Array.isArray(item.tags)) {
        continue;
      }
      if (videoTagCacheKey(item.bvid, item.aid) === '') {
        continue;
      }
      targets.push(item);
    }
    if (targets.length === 0 || Date.now() < VideoTagHydrator.backoffUntilMs) {
      return;
    }
    const batchTask: Promise<void> = VideoTagHydrator.hydrateBatch(targets).catch(() => {});
    let timerId: number = -1;
    const timeoutTask: Promise<void> = new Promise<void>((resolve: () => void) => {
      timerId = setTimeout(() => {
        timerId = -1;
        resolve();
      }, Math.max(200, maxWaitMs));
    });
    await Promise.race([batchTask, timeoutTask]);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
    if (cachedHits > 0) {
      DiagLog.record('RCMD', 'tag_hydrate_ok cached=' + String(cachedHits) + ' targets=' + String(targets.length));
    }
  }
}
