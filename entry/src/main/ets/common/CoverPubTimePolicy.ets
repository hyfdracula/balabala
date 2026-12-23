import { StorageKeys } from './StorageKeys';
import { VideoCardItem } from './Types';

/**
 * 视频封面发布时间角标纯逻辑决策引擎与共享 UI 徽章（零 HarmonyOS SDK 运行期依赖）：
 * - 默认关闭（`SHOW_COVER_PUB_TIME_DEFAULT = false`），严格保持既有卡片样式与行为；
 * - 开启后在视频封面右上角以深色半透胶囊清晰呈现发布时间（如「2天前」「11-24」「2025-11-24」），
 *   彻底解决多列模式不展示发布时间以及双列/大封面模式下长 UP 主昵称挤掉尾部时间的问题；
 * - 统一处理直播过滤、非发布时间语境屏蔽（如观看历史 `view_at` / 稍后再看 `add_at` / 收藏时间 `fav_time`）、
 *   紧凑封面尺寸适配、卡片底部重复时间去重以及 App 推荐流批量发布时间补全与响应式缓存。
 */

export const SHOW_COVER_PUB_TIME_DEFAULT: boolean = false;

export interface CoverPubTimeOptions {
  enabled: boolean;
  pubdate: number;
  isLive: boolean;
  allowCoverPubTime?: boolean;
  coverWidthVp?: number;
  compactGrid?: boolean;
  isCompactCover?: boolean;
  nowMs?: number;
}

export interface CoverPubTimePlan {
  showOnCover: boolean;
  text: string;
  compact: boolean;
  hideBottomDuplicate: boolean;
}

const EMPTY_COVER_PUB_TIME_PLAN: CoverPubTimePlan = {
  showOnCover: false,
  text: '',
  compact: false,
  hideBottomDuplicate: false
};

const MIN_VALID_UNIX_SEC: number = 946684800; // 2000-01-01 00:00:00 UTC

function padTwo(n: number): string {
  return n < 10 ? ('0' + String(n)) : String(n);
}

function parsePositiveUnixSec(raw: Object | undefined | null): number {
  if (raw === undefined || raw === null) {
    return 0;
  }
  let num: number = 0;
  if (typeof raw === 'number') {
    num = raw;
  } else if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed === '') {
      return 0;
    }
    num = Number(trimmed);
  } else {
    return 0;
  }
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  const sec: number = num > 1000000000000 ? Math.floor(num / 1000) : Math.floor(num);
  return sec >= MIN_VALID_UNIX_SEC ? sec : 0;
}

/**
 * 格式化视频封面发布时间文案（与 Format.relativeTime 口径一致，并支持单测注入当前时间）：
 * - 60 秒内：「刚刚」（兼容轻微本地时钟偏移）
 * - 1 小时内：「N分钟前」
 * - 24 小时内：「N小时前」
 * - 7 天内：「N天前」
 * - 同年：「MM-DD」
 * - 跨年：「YYYY-MM-DD」
 */
export function formatCoverPubTimeText(unixSec: number, nowMs: number = Date.now()): string {
  if (!Number.isFinite(unixSec) || unixSec <= 0) {
    return '';
  }
  const safeNowMs: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : Date.now();
  const cleanSec: number = unixSec > 1000000000000 ? Math.floor(unixSec / 1000) : Math.floor(unixSec);
  if (cleanSec <= 0) {
    return '';
  }
  const nowSec: number = Math.floor(safeNowMs / 1000);
  const diff: number = nowSec - cleanSec;
  if (diff < 60) {
    return '刚刚';
  }
  if (diff < 3600) {
    return String(Math.floor(diff / 60)) + '分钟前';
  }
  if (diff < 86400) {
    return String(Math.floor(diff / 3600)) + '小时前';
  }
  if (diff < 86400 * 7) {
    return String(Math.floor(diff / 86400)) + '天前';
  }
  const d: Date = new Date(cleanSec * 1000);
  const now: Date = new Date(safeNowMs);
  const mon: string = padTwo(d.getMonth() + 1);
  const day: string = padTwo(d.getDate());
  if (d.getFullYear() === now.getFullYear()) {
    return mon + '-' + day;
  }
  return String(d.getFullYear()) + '-' + mon + '-' + day;
}

/**
 * 统一决策单张视频卡片的封面发布时间角标显示方案与底部重复文案抑制策略。
 */
export function resolveCoverPubTimePlan(opts: CoverPubTimeOptions): CoverPubTimePlan {
  if (!opts.enabled || opts.isLive || opts.allowCoverPubTime === false) {
    return EMPTY_COVER_PUB_TIME_PLAN;
  }
  const text: string = formatCoverPubTimeText(opts.pubdate, opts.nowMs);
  if (text === '') {
    return EMPTY_COVER_PUB_TIME_PLAN;
  }
  const widthCompact: boolean = opts.coverWidthVp !== undefined &&
    Number.isFinite(opts.coverWidthVp) &&
    opts.coverWidthVp > 0 &&
    opts.coverWidthVp < 156;
  const compact: boolean = opts.compactGrid === true || opts.isCompactCover === true || widthCompact;
  return {
    showOnCover: true,
    text: text,
    compact: compact,
    hideBottomDuplicate: true
  };
}

/**
 * 从 B 站 App 推荐流卡片对象（`/x/v2/feed/index`）防御性提取发布时间戳（秒）：
 * 依次尝试 `obj.pubdate` / `obj.ctime` / `args.pubdate` / `args.ctime` / `player_args.pubdate` / `player_args.ctime`，
 * 若接口未返回有效时间戳则回落 `0`（绝不伪造时间）。
 */
export function extractAppFeedPubdate(
  obj: Record<string, Object> | null,
  args: Record<string, Object> | null,
  playerArgs: Record<string, Object> | null
): number {
  const candidates: Array<Object | undefined | null> = [
    obj !== null ? obj['pubdate'] : undefined,
    obj !== null ? obj['ctime'] : undefined,
    args !== null ? args['pubdate'] : undefined,
    args !== null ? args['ctime'] : undefined,
    playerArgs !== null ? playerArgs['pubdate'] : undefined,
    playerArgs !== null ? playerArgs['ctime'] : undefined
  ];
  for (let i = 0; i < candidates.length; i++) {
    const sec: number = parsePositiveUnixSec(candidates[i]);
    if (sec > 0) {
      return sec;
    }
  }
  return 0;
}

const MAX_PUBDATE_CACHE_SIZE: number = 1500;

function parsePositiveAid(raw: Object | undefined | null): number {
  if (raw === undefined || raw === null) {
    return 0;
  }
  let num: number = 0;
  if (typeof raw === 'number') {
    num = raw;
  } else if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed === '') {
      return 0;
    }
    const clean: string = (trimmed.startsWith('av') || trimmed.startsWith('AV'))
      ? trimmed.substring(2)
      : trimmed;
    num = Number(clean);
  } else {
    return 0;
  }
  if (!Number.isSafeInteger(num) || num <= 0) {
    return 0;
  }
  return Math.floor(num);
}

/**
 * 构造 B 站批量稿件元信息查询参数（`resources=aid1:2,aid2:2,...`，`2` 代表视频稿件）：
 * 供 `/x/v3/fav/resource/infos` 与 `/medialist/gateway/base/resource/infos` 共享使用。
 */
export function buildBatchResourceInfosQuery(aids: number[], maxCount: number = 30): string {
  const cap: number = Math.max(1, Math.min(50, Math.floor(maxCount)));
  const seen: Set<number> = new Set<number>();
  const parts: string[] = [];
  for (let i = 0; i < aids.length && parts.length < cap; i++) {
    const aid: number = parsePositiveAid(aids[i]);
    if (aid > 0 && !seen.has(aid)) {
      seen.add(aid);
      parts.push(String(aid) + ':2');
    }
  }
  return parts.join(',');
}

/**
 * 解析 B 站批量稿件元信息响应中的真实发布时间（`aid -> unixSec`）：
 * - 兼容数组形态（`/x/v3/fav/resource/infos` & `/medialist/gateway/base/resource/infos`）
 *   以及对象字典形态（如 `{ "av123": { aid, pubdate, ctime } }`）；
 * - 严格按 `pubtime` > `pubdate` > `ctime` 优先级取值，确保与 Web 推荐流 `pubdate` 逐秒对齐
 *   （预约/定时发布稿件的 `ctime` 为投稿时间，可能早于公开 `pubtime` 数天，仅作末位兜底）。
 */
export function parseBatchResourcePubdates(rawData: Object | undefined | null): Map<number, number> {
  const out: Map<number, number> = new Map<number, number>();
  if (rawData === undefined || rawData === null || typeof rawData !== 'object') {
    return out;
  }
  const ingestEntry = (entryRaw: Object | undefined | null, fallbackKey?: string): void => {
    if (entryRaw === undefined || entryRaw === null || typeof entryRaw !== 'object' || Array.isArray(entryRaw)) {
      return;
    }
    const entry: Record<string, Object> = entryRaw as Record<string, Object>;
    let aid: number = parsePositiveAid(entry['id']);
    if (aid <= 0) {
      aid = parsePositiveAid(entry['aid']);
    }
    if (aid <= 0 && fallbackKey !== undefined) {
      aid = parsePositiveAid(fallbackKey);
    }
    if (aid <= 0) {
      return;
    }
    let pubSec: number = parsePositiveUnixSec(entry['pubtime']);
    if (pubSec <= 0) {
      pubSec = parsePositiveUnixSec(entry['pubdate']);
    }
    if (pubSec <= 0) {
      pubSec = parsePositiveUnixSec(entry['ctime']);
    }
    if (pubSec > 0) {
      out.set(aid, pubSec);
    }
  };
  if (Array.isArray(rawData)) {
    const arr: Object[] = rawData as Object[];
    for (let i = 0; i < arr.length; i++) {
      ingestEntry(arr[i]);
    }
    return out;
  }
  const dict: Record<string, Object> = rawData as Record<string, Object>;
  const keys: string[] = Object.keys(dict);
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    ingestEntry(dict[k], k);
  }
  return out;
}

/**
 * 全站视频发布时间戳有界内存缓存与响应式通知器（零 HarmonyOS SDK 运行期依赖）：
 * - 解决 B 站 App 端推荐流（`/x/v2/feed/index`）服务端完全不返回 `pubdate`/`ctime` 的协议缺失；
 * - 统一承接批量补全、Web 端/搜索/详情页顺路预热与旧快照/预缓存池自动自愈；
 * - 通过 `StorageKeys.VIDEO_PUBDATE_REV` 驱动在屏卡片原位响应式刷新，不重建 ForEach 行、零封面闪烁。
 */
export class VideoPubdateCache {
  private static cache: Map<number, number> = new Map<number, number>();
  private static revSeq: number = 1;

  private static bumpRev(): void {
    VideoPubdateCache.revSeq += 1;
    AppStorage.setOrCreate(StorageKeys.VIDEO_PUBDATE_REV, VideoPubdateCache.revSeq);
  }

  private static putEntry(aid: number, pubdate: number): boolean {
    const cleanAid: number = parsePositiveAid(aid);
    const cleanPub: number = parsePositiveUnixSec(pubdate);
    if (cleanAid <= 0 || cleanPub <= 0) {
      return false;
    }
    const prev: number | undefined = VideoPubdateCache.cache.get(cleanAid);
    if (prev === cleanPub) {
      return false;
    }
    if (prev !== undefined) {
      VideoPubdateCache.cache.delete(cleanAid);
    } else if (VideoPubdateCache.cache.size >= MAX_PUBDATE_CACHE_SIZE) {
      const oldest = VideoPubdateCache.cache.keys().next();
      if (!oldest.done && oldest.value !== undefined) {
        VideoPubdateCache.cache.delete(oldest.value);
      }
    }
    VideoPubdateCache.cache.set(cleanAid, cleanPub);
    return true;
  }

  static get(aid: number): number {
    const cleanAid: number = parsePositiveAid(aid);
    if (cleanAid <= 0) {
      return 0;
    }
    const hit: number | undefined = VideoPubdateCache.cache.get(cleanAid);
    return hit !== undefined ? hit : 0;
  }

  static resolve(rawPubdate: number, aid: number): number {
    const direct: number = parsePositiveUnixSec(rawPubdate);
    if (direct > 0) {
      return direct;
    }
    return VideoPubdateCache.get(aid);
  }

  /** 静默写入缓存（用于 Web/搜索流解析顺路预热，不触发无谓的全局 UI 刷新通知） */
  static rememberSilent(aid: number, pubdate: number): boolean {
    return VideoPubdateCache.putEntry(aid, pubdate);
  }

  /** 写入单条视频发布时间，若有新增/变更则通知在屏卡片原位刷新 */
  static remember(aid: number, pubdate: number): boolean {
    const changed: boolean = VideoPubdateCache.putEntry(aid, pubdate);
    if (changed) {
      VideoPubdateCache.bumpRev();
    }
    return changed;
  }

  /** 批量写入视频发布时间，整批合并仅触发一次响应式刷新 */
  static rememberBatch(entries: Map<number, number>): number {
    if (entries.size === 0) {
      return 0;
    }
    let changedCount: number = 0;
    entries.forEach((pubSec: number, aid: number) => {
      if (VideoPubdateCache.putEntry(aid, pubSec)) {
        changedCount += 1;
      }
    });
    if (changedCount > 0) {
      VideoPubdateCache.bumpRev();
    }
    return changedCount;
  }

  /** 将已命中缓存的发布时间原位回填到卡片列表中，返回回填条数 */
  static applyCachedPubdates(items: VideoCardItem[]): number {
    let applied: number = 0;
    for (let i = 0; i < items.length; i++) {
      const it: VideoCardItem = items[i];
      if (it.isLive || it.isBangumi === true || it.aid <= 0) {
        continue;
      }
      if (parsePositiveUnixSec(it.pubdate) > 0) {
        continue;
      }
      const cached: number = VideoPubdateCache.get(it.aid);
      if (cached > 0) {
        it.pubdate = cached;
        applied += 1;
      }
    }
    return applied;
  }

  /** 收集列表中尚未具备有效发布时间且未命中缓存的非直播视频 aid（去重保序） */
  static collectMissingAids(items: VideoCardItem[], maxCount: number = 60): number[] {
    const cap: number = Math.max(1, Math.floor(maxCount));
    const seen: Set<number> = new Set<number>();
    const out: number[] = [];
    for (let i = 0; i < items.length && out.length < cap; i++) {
      const it: VideoCardItem = items[i];
      if (it.isLive || it.isBangumi === true) {
        continue;
      }
      if (parsePositiveUnixSec(it.pubdate) > 0) {
        continue;
      }
      const cleanAid: number = parsePositiveAid(it.aid);
      if (cleanAid <= 0 || seen.has(cleanAid)) {
        continue;
      }
      if (VideoPubdateCache.get(cleanAid) > 0) {
        continue;
      }
      seen.add(cleanAid);
      out.push(cleanAid);
    }
    return out;
  }

  static size(): number {
    return VideoPubdateCache.cache.size;
  }

  static resetForTests(): void {
    VideoPubdateCache.cache.clear();
    VideoPubdateCache.revSeq = 1;
    AppStorage.setOrCreate(StorageKeys.VIDEO_PUBDATE_REV, VideoPubdateCache.revSeq);
  }
}

/**
 * 视频封面右上角发布时间半透徽章：
 * - 封面顶部无底部渐变暗幕托底，采用 `#A6000000` 高对比暗底 + 极细微白边（`#2EFFFFFF`），
 *   与右下角叠加于底部渐变之上的时长胶囊视觉权重一致，无论纯白/亮黄字幕封面还是 AMOLED 纯黑封面均清晰可读；
 * - 全程 `HitTestMode.None` 透传手势，不影响封面点击与长按预览；`flexShrink(0)` 防止窄屏被左侧角标挤压截断。
 */
@Component
export struct CoverPubTimeBadge {
  @Prop text: string = '';
  @Prop compact: boolean = false;
  @Prop largeHero: boolean = false;

  build() {
    Text(this.text)
      .fontSize(this.largeHero ? 10 : (this.compact ? 8.5 : 9.5))
      .maxFontScale(this.compact ? 1.1 : 1.15)
      .fontWeight(FontWeight.Medium)
      .fontColor('#FAFFFFFF')
      .maxLines(1)
      .padding(this.largeHero
        ? { left: 7, right: 7, top: 2.5, bottom: 2.5 }
        : (this.compact
          ? { left: 4, right: 4, top: 1.5, bottom: 1.5 }
          : { left: 5, right: 5, top: 1.5, bottom: 1.5 }))
      .borderRadius(this.largeHero ? 6 : (this.compact ? 4 : 5))
      .backgroundColor('#A6000000')
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .flexShrink(0)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityText('发布时间 ' + this.text)
  }
}
