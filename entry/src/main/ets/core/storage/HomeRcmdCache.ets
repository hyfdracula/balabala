import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { VideoPubdateCache } from '../../common/CoverPubTimePolicy';
import { DiagLog } from '../../common/DiagLog';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { Motion } from '../../common/Motion';
import { VideoCardItem } from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../api/BiliFeedApi';
import { HomeFilterEngine } from '../filter/HomeFilterEngine';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';
import { md5Hex } from '../net/Md5';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, HomeFilterConfig, PrefsStore } from './PrefsStore';
import { WatchProgressSync } from './WatchProgressSync';

export interface RcmdPoolSet {
  id: string;
  createdAt: number;
  contextKey: string;
  items: VideoCardItem[];
}

interface PoolIndexDisk {
  version: number;
  nextFreshIdx: number;
  sets: RcmdPoolSet[];
}

const CACHE_SUBDIR: string = 'rcmd_covers';
const INDEX_FILE_NAME: string = 'pool_index.json';
const INDEX_VERSION: number = 3;
const MAX_POOL_SETS_WIFI: number = 4;
const MAX_POOL_SETS_CELL: number = 2;
const SET_TTL_MS: number = 72 * 60 * 60 * 1000;
const TARGET_ITEMS_PER_SET: number = 20;
const MAX_ITEMS_PER_SET: number = 30;
const MIN_ITEMS_PER_SET: number = 6;
const DOWNLOAD_CONCURRENCY: number = 2;
const REFRESH_PREFETCH_CONCURRENCY: number = 6;
const MAX_RECENT_PREFETCH_HASHES: number = 72;
const MIN_COVER_BYTES: number = 256;
const MAX_COVER_BYTES: number = 4 * 1024 * 1024;
const REFILL_DELAY_MS: number = 550;
const REFILL_IMMEDIATE_DELAY_MS: number = 80;

function itemDedupKey(item: VideoCardItem): string {
  return BiliFeedApi.canonicalVideoKey(item);
}

function cloneVideoCard(src: VideoCardItem, newId: string): VideoCardItem {
  const copy: VideoCardItem = {
    id: newId,
    bvid: src.bvid,
    aid: src.aid,
    cid: src.cid,
    title: src.title,
    cover: src.cover,
    ownerName: src.ownerName,
    ownerMid: src.ownerMid,
    ownerFace: src.ownerFace,
    viewCount: src.viewCount,
    danmakuCount: src.danmakuCount,
    likeCount: src.likeCount,
    replyCount: src.replyCount,
    favoriteCount: src.favoriteCount,
    duration: src.duration,
    pubdate: VideoPubdateCache.resolve(src.pubdate, src.aid),
    tname: src.tname,
    tags: Array.isArray(src.tags) ? src.tags.slice() : undefined,
    badgeText: src.badgeText,
    isLive: src.isLive,
    roomId: src.roomId,
    progressSec: src.progressSec,
    width: src.width,
    height: src.height,
    isChargeOnly: src.isChargeOnly,
    tid: src.tid,
    trackId: src.trackId,
    is360: src.is360,
    argueMsg: src.argueMsg,
    argueLink: src.argueLink,
    isAigc: src.isAigc,
    isFollowed: src.isFollowed
  };
  return copy;
}

function sniffImageExt(buf: ArrayBuffer, contentType: string): string {
  const bytes: Uint8Array = new Uint8Array(buf);
  if (bytes.length < 4) {
    return '';
  }
  if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
    bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A) {
    return 'png';
  }
  if (bytes.length >= 12 &&
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return 'webp';
  }
  if (bytes.length >= 6 &&
    bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38 &&
    (bytes[4] === 0x37 || bytes[4] === 0x39) && bytes[5] === 0x61) {
    return 'gif';
  }
  if (bytes[0] === 0x42 && bytes[1] === 0x4D) {
    return 'bmp';
  }
  if (bytes.length >= 12 &&
    bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const brand: string = String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]).toLowerCase();
    if (brand === 'avif' || brand === 'avis') {
      return 'avif';
    }
    if (brand === 'heic' || brand === 'heix' || brand === 'hevc' || brand === 'mif1' || brand === 'msf1') {
      return 'heic';
    }
  }
  const ct: string = contentType.toLowerCase();
  if (ct.indexOf('text/') >= 0 || ct.indexOf('application/json') >= 0 || ct.indexOf('html') >= 0) {
    return '';
  }
  if (ct.indexOf('image/webp') >= 0) {
    return 'webp';
  }
  if (ct.indexOf('image/jpeg') >= 0 || ct.indexOf('image/jpg') >= 0) {
    return 'jpg';
  }
  if (ct.indexOf('image/png') >= 0) {
    return 'png';
  }
  return '';
}

function isValidHttpUrl(url: string): boolean {
  return url.startsWith('https://') || url.startsWith('http://');
}

/**
 * 首页推荐多套本地预缓存池与封面磁盘缓存引擎：
 * - 在应用沙箱 cacheDir/rcmd_covers 下持久化储存多套（Wi-Fi 4 套，蜂窝 2 套）完整推荐列表及其视频封面；
 * - 每次冷启动或下拉刷新直接取出一套已就绪本地推荐与本地封面瞬时呈现（零网络等待、零灰块闪屏）；
 * - 消费后在后台低并发（3 路）静默预拉取下一套推荐与封面补齐缓存池，并自动清理过期与孤儿封面文件；
 * - 严守账号/推荐源/游客模式/筛选规则上下文隔离与蜂窝省流模式克制策略，item.cover 始终保持原始 HTTPS 链接不破坏详情/历史/接续。
 */
export class HomeRcmdCache {
  private static cacheDirPath: string = '';
  private static initialized: boolean = false;
  private static hookRegistered: boolean = false;
  private static poolSets: RcmdPoolSet[] = [];
  private static nextFreshIdx: number = 1;
  private static sessionItems: VideoCardItem[] = [];
  private static sessionContextKey: string = '';
  private static sessionDividerCount: number = 0;
  private static lastConsumedItems: VideoCardItem[] = [];
  private static carryoverItems: VideoCardItem[] = [];
  private static carryoverContextKey: string = '';
  private static pendingRefillItems: VideoCardItem[] = [];
  private static hashToFileName: Map<string, string> = new Map<string, string>();
  private static urlToHashCache: Map<string, string> = new Map<string, string>();
  private static urlToUriCache: Map<string, string> = new Map<string, string>();
  private static inflightDownloads: Map<string, Promise<boolean>> = new Map<string, Promise<boolean>>();
  private static recentPrefetchHashes: string[] = [];
  private static refillTimer: number = -1;
  private static refillRunning: boolean = false;
  private static refillQueued: boolean = false;
  private static refillPageSize: number = 20;
  private static generation: number = 0;
  private static batchSeq: number = 0;
  private static persistPending: boolean = false;
  private static persistDeferredByScroll: boolean = false;
  private static refillDeferredByScroll: boolean = false;
  private static persistDeferredByPlayer: boolean = false;
  private static refillDeferredByPlayer: boolean = false;
  private static persistDeferredByMotion: boolean = false;
  private static refillDeferredByMotion: boolean = false;
  private static userScrolling: boolean = false;
  private static scrollIdleTimer: number = -1;
  private static externalScrollSources: Set<string> = new Set<string>();
  private static externalScrollIdleTimer: number = -1;
  private static externalScrollCooldownActive: boolean = false;

  private static hashUrl(url: string): string {
    const cached: string | undefined = HomeRcmdCache.urlToHashCache.get(url);
    if (cached !== undefined) {
      return cached;
    }
    const h: string = md5Hex(url);
    if (HomeRcmdCache.urlToHashCache.size > 600) {
      HomeRcmdCache.urlToHashCache.clear();
    }
    HomeRcmdCache.urlToHashCache.set(url, h);
    return h;
  }

  /** 告知预缓存引擎用户是否正在滑动首页：滑动期间暂停后台补池与孤儿清理，杜绝抢占 UI 主线程与磁盘 IO 导致掉帧 */
  static setScrollActive(active: boolean): void {
    if (active) {
      if (HomeRcmdCache.scrollIdleTimer >= 0) {
        clearTimeout(HomeRcmdCache.scrollIdleTimer);
        HomeRcmdCache.scrollIdleTimer = -1;
      }
      HomeRcmdCache.userScrolling = true;
      return;
    }
    if (!HomeRcmdCache.userScrolling && HomeRcmdCache.scrollIdleTimer < 0) {
      return;
    }
    if (HomeRcmdCache.scrollIdleTimer >= 0) {
      clearTimeout(HomeRcmdCache.scrollIdleTimer);
      HomeRcmdCache.scrollIdleTimer = -1;
    }
    HomeRcmdCache.scrollIdleTimer = setTimeout(() => {
      HomeRcmdCache.scrollIdleTimer = -1;
      HomeRcmdCache.userScrolling = false;
      if (HomeRcmdCache.persistDeferredByScroll) {
        HomeRcmdCache.persistDeferredByScroll = false;
        HomeRcmdCache.schedulePersistAndPrune();
      }
      if (HomeRcmdCache.refillDeferredByScroll) {
        HomeRcmdCache.refillDeferredByScroll = false;
        HomeRcmdCache.scheduleRefill(HomeRcmdCache.refillPageSize);
      }
    }, 800);
  }

  static setExternalScrollActive(sourceId: string, active: boolean): void {
    const key: string = sourceId.trim();
    if (key === '') {
      return;
    }
    if (active) {
      if (HomeRcmdCache.externalScrollIdleTimer >= 0) {
        clearTimeout(HomeRcmdCache.externalScrollIdleTimer);
        HomeRcmdCache.externalScrollIdleTimer = -1;
      }
      HomeRcmdCache.externalScrollCooldownActive = false;
      HomeRcmdCache.externalScrollSources.add(key);
      return;
    }
    if (!HomeRcmdCache.externalScrollSources.has(key)) {
      return;
    }
    HomeRcmdCache.externalScrollSources.delete(key);
    if (HomeRcmdCache.externalScrollSources.size === 0 && !HomeRcmdCache.userScrolling) {
      if (HomeRcmdCache.externalScrollIdleTimer >= 0) {
        clearTimeout(HomeRcmdCache.externalScrollIdleTimer);
      }
      HomeRcmdCache.externalScrollCooldownActive = true;
      HomeRcmdCache.externalScrollIdleTimer = setTimeout(() => {
        HomeRcmdCache.externalScrollIdleTimer = -1;
        HomeRcmdCache.externalScrollCooldownActive = false;
        if (HomeRcmdCache.isUserScrolling()) {
          return;
        }
        if (HomeRcmdCache.persistDeferredByScroll) {
          HomeRcmdCache.persistDeferredByScroll = false;
          HomeRcmdCache.schedulePersistAndPrune();
        }
        if (HomeRcmdCache.refillDeferredByScroll) {
          HomeRcmdCache.refillDeferredByScroll = false;
          HomeRcmdCache.scheduleRefill(HomeRcmdCache.refillPageSize);
        }
      }, 450);
    }
  }

  static isUserScrolling(): boolean {
    return HomeRcmdCache.userScrolling ||
      HomeRcmdCache.externalScrollSources.size > 0 ||
      HomeRcmdCache.externalScrollCooldownActive;
  }

  private static isPlayerRouteActive(): boolean {
    return AppStorage.get<boolean>('playerRouteActive') === true;
  }

  private static isAnimationPriorityBusy(): boolean {
    return Motion.isTransitionPriorityActive();
  }

  private static onTransitionPriorityIdle(): void {
    if (HomeRcmdCache.isAnimationPriorityBusy()) {
      return;
    }
    if (HomeRcmdCache.persistDeferredByMotion) {
      HomeRcmdCache.persistDeferredByMotion = false;
      HomeRcmdCache.schedulePersistAndPrune();
    }
    if (HomeRcmdCache.refillDeferredByMotion) {
      HomeRcmdCache.refillDeferredByMotion = false;
      HomeRcmdCache.scheduleRefill(HomeRcmdCache.refillPageSize);
    }
  }

  /** 若当前正处于一镜到底/全屏/界面切屏等高优先级动画窗口，短暂让出主线程直到动画收敛 */
  private static async yieldIfAnimationBusy(expectedGen: number): Promise<void> {
    let tries: number = 0;
    while (tries < 14 && expectedGen === HomeRcmdCache.generation && HomeRcmdCache.isAnimationPriorityBusy()) {
      tries += 1;
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => { resolve(); }, 60);
      });
    }
  }

  /** 离开视频播放页后恢复被暂缓的首页预缓存池补齐与索引落盘 */
  static onPlayerRouteExited(): void {
    if (HomeRcmdCache.isPlayerRouteActive()) {
      return;
    }
    if (HomeRcmdCache.persistDeferredByPlayer) {
      HomeRcmdCache.persistDeferredByPlayer = false;
      HomeRcmdCache.schedulePersistAndPrune();
    }
    if (HomeRcmdCache.refillDeferredByPlayer) {
      HomeRcmdCache.refillDeferredByPlayer = false;
      HomeRcmdCache.scheduleRefill(HomeRcmdCache.refillPageSize);
    }
  }

  static init(ctx: common.UIAbilityContext): void {
    HomeRcmdCache.cacheDirPath = ctx.cacheDir + '/' + CACHE_SUBDIR;
    if (!HomeRcmdCache.hookRegistered) {
      HomeRcmdCache.hookRegistered = true;
      NetUtil.registerCacheClearHook(() => {
        HomeRcmdCache.clearAll();
      });
      Motion.registerTransitionIdleHook(() => {
        HomeRcmdCache.onTransitionPriorityIdle();
      });
      WatchProgressSync.setOnWatchedKeysHook((keys: Set<string>) => {
        HomeRcmdCache.pruneWatchedKeys(keys);
      });
    }
    HomeRcmdCache.scanDiskFiles();
    HomeRcmdCache.loadIndexFromDisk();
    HomeRcmdCache.initialized = true;
  }

  private static ensureInitialized(): boolean {
    if (HomeRcmdCache.initialized && HomeRcmdCache.cacheDirPath !== '') {
      return true;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return false;
    }
    HomeRcmdCache.init(ctx);
    return true;
  }

  private static ensureDirExists(): boolean {
    if (!HomeRcmdCache.ensureInitialized()) {
      return false;
    }
    try {
      if (!fileIo.accessSync(HomeRcmdCache.cacheDirPath)) {
        fileIo.mkdirSync(HomeRcmdCache.cacheDirPath, true);
      }
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static scanDiskFiles(): void {
    HomeRcmdCache.hashToFileName.clear();
    HomeRcmdCache.urlToUriCache.clear();
    if (HomeRcmdCache.cacheDirPath === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(HomeRcmdCache.cacheDirPath)) {
        return;
      }
      const entries: string[] = fileIo.listFileSync(HomeRcmdCache.cacheDirPath);
      for (let i = 0; i < entries.length; i++) {
        const name: string = entries[i];
        if (name === INDEX_FILE_NAME) {
          continue;
        }
        const full: string = HomeRcmdCache.cacheDirPath + '/' + name;
        if (name.endsWith('.tmp')) {
          try {
            fileIo.unlinkSync(full);
          } catch (_ue) {
          }
          continue;
        }
        const dotIdx: number = name.lastIndexOf('.');
        if (dotIdx === 32) {
          const hash: string = name.substring(0, 32);
          HomeRcmdCache.hashToFileName.set(hash, name);
        }
      }
    } catch (_e) {
    }
  }

  private static loadIndexFromDisk(): void {
    HomeRcmdCache.poolSets = [];
    if (HomeRcmdCache.cacheDirPath === '') {
      return;
    }
    const indexPath: string = HomeRcmdCache.cacheDirPath + '/' + INDEX_FILE_NAME;
    try {
      if (!fileIo.accessSync(indexPath)) {
        return;
      }
      const raw: string = fileIo.readTextSync(indexPath);
      if (raw.trim() === '') {
        return;
      }
      const parsed = JSON.parse(raw) as PoolIndexDisk;
      if (parsed === null || typeof parsed !== 'object') {
        return;
      }
      if (parsed.version !== INDEX_VERSION) {
        return;
      }
      if (typeof parsed.nextFreshIdx === 'number' && Number.isFinite(parsed.nextFreshIdx) && parsed.nextFreshIdx >= 1) {
        HomeRcmdCache.nextFreshIdx = Math.min(9999, Math.floor(parsed.nextFreshIdx));
      }
      if (Array.isArray(parsed.sets)) {
        const now: number = Date.now();
        for (let i = 0; i < parsed.sets.length && HomeRcmdCache.poolSets.length < MAX_POOL_SETS_WIFI; i++) {
          const s: RcmdPoolSet = parsed.sets[i];
          if (s !== null && typeof s === 'object' &&
            typeof s.id === 'string' && typeof s.contextKey === 'string' &&
            typeof s.createdAt === 'number' && (now - s.createdAt) <= SET_TTL_MS &&
            Array.isArray(s.items) && s.items.length >= MIN_ITEMS_PER_SET) {
            HomeRcmdCache.poolSets.push({
              id: s.id,
              createdAt: s.createdAt,
              contextKey: s.contextKey,
              items: s.items.slice(0, MAX_ITEMS_PER_SET)
            });
          }
        }
      }
    } catch (_e) {
      HomeRcmdCache.poolSets = [];
    }
  }

  private static async persistIndexAsync(expectedGen: number): Promise<void> {
    if (expectedGen !== HomeRcmdCache.generation || !HomeRcmdCache.ensureDirExists()) {
      return;
    }
    const payload: PoolIndexDisk = {
      version: INDEX_VERSION,
      nextFreshIdx: HomeRcmdCache.nextFreshIdx,
      sets: HomeRcmdCache.poolSets
    };
    const jsonText: string = JSON.stringify(payload);
    const finalPath: string = HomeRcmdCache.cacheDirPath + '/' + INDEX_FILE_NAME;
    const tmpPath: string = finalPath + '.' + String(Date.now()) + '.tmp';
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      await fileIo.write(file.fd, jsonText);
      await fileIo.close(file.fd);
      file = null;
      if (expectedGen !== HomeRcmdCache.generation) {
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_ue) {
        }
        return;
      }
      await fileIo.rename(tmpPath, finalPath);
    } catch (_e) {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
    }
  }

  private static schedulePersistAndPrune(): void {
    if (HomeRcmdCache.userScrolling) {
      HomeRcmdCache.persistDeferredByScroll = true;
      return;
    }
    if (HomeRcmdCache.isPlayerRouteActive()) {
      HomeRcmdCache.persistDeferredByPlayer = true;
      return;
    }
    if (HomeRcmdCache.isAnimationPriorityBusy()) {
      HomeRcmdCache.persistDeferredByMotion = true;
      return;
    }
    if (HomeRcmdCache.persistPending) {
      return;
    }
    HomeRcmdCache.persistPending = true;
    const gen: number = HomeRcmdCache.generation;
    setTimeout(() => {
      HomeRcmdCache.persistPending = false;
      if (gen !== HomeRcmdCache.generation) {
        return;
      }
      if (HomeRcmdCache.userScrolling) {
        HomeRcmdCache.persistDeferredByScroll = true;
        return;
      }
      if (HomeRcmdCache.isPlayerRouteActive()) {
        HomeRcmdCache.persistDeferredByPlayer = true;
        return;
      }
      if (HomeRcmdCache.isAnimationPriorityBusy()) {
        HomeRcmdCache.persistDeferredByMotion = true;
        return;
      }
      void HomeRcmdCache.pruneOrphanCoverFilesAsync(gen).then(() => {
        if (gen === HomeRcmdCache.generation) {
          void HomeRcmdCache.persistIndexAsync(gen);
        }
      });
    }, 180);
  }

  private static authIdentityTag(): string {
    return BiliHttp.authIdentityTag();
  }

  /** 生成首页快照隔离上下文指纹（隔离账号、推荐源与游客模式，筛选规则由恢复时实时过滤） */
  static snapshotContextKey(): string {
    const cfg: AppSettings = PrefsStore.settings();
    const authTag: string = HomeRcmdCache.authIdentityTag();
    const mode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
    const guest: string = cfg.guestRcmdMode ? '1' : '0';
    return authTag + '|' + mode + '|' + guest;
  }

  /** 生成推荐上下文指纹：隔离账号、推荐源（web/app/merge）、游客模式及筛选阈值/白名单配置 */
  static currentContextKey(): string {
    const cfg: AppSettings = PrefsStore.settings();
    const authTag: string = HomeRcmdCache.authIdentityTag();
    const mode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
    const guest: string = cfg.guestRcmdMode ? '1' : '0';
    const hf: HomeFilterConfig = cfg.homeFilter;
    let filterSig: string = 'off';
    if (hf.enabled || hf.blockChargeOnly) {
      const rawFilter: string = [
        hf.enabled ? '1' : '0',
        hf.strictMode ? '1' : '0',
        hf.blockChargeOnly ? '1' : '0',
        String(hf.minViews),
        String(hf.minLikeRatePct),
        String(hf.minDurationSec),
        String(hf.maxDurationSec),
        String(hf.maxPubAgeDays),
        hf.onlyUps.join(','),
        hf.onlyKeywords.join(','),
        hf.onlyTags.join(','),
        hf.blockedTags.join(','),
        hf.onlyZones.join(','),
        hf.blockedZones.join(',')
      ].join('|');
      filterSig = md5Hex(rawFilter).substring(0, 10);
    }
    return authTag + '|' + mode + '|' + guest + '|' + filterSig;
  }

  static nextFreshIndex(): number {
    const idx: number = HomeRcmdCache.nextFreshIdx;
    HomeRcmdCache.nextFreshIdx = idx >= 9999 ? 1 : (idx + 1);
    return idx;
  }

  static getSessionItems(): VideoCardItem[] {
    if (HomeRcmdCache.sessionItems.length === 0) {
      return [];
    }
    if (HomeRcmdCache.sessionContextKey !== HomeRcmdCache.currentContextKey()) {
      HomeRcmdCache.sessionItems = [];
      HomeRcmdCache.sessionContextKey = '';
      HomeRcmdCache.sessionDividerCount = 0;
      return [];
    }
    return HomeRcmdCache.sessionItems.slice();
  }

  static getSessionDividerCount(): number {
    if (HomeRcmdCache.sessionItems.length === 0 ||
      HomeRcmdCache.sessionContextKey !== HomeRcmdCache.currentContextKey()) {
      return 0;
    }
    return HomeRcmdCache.sessionDividerCount;
  }

  static setSessionItems(items: VideoCardItem[], dividerCount?: number): void {
    HomeRcmdCache.sessionItems = items.slice(0, 60);
    HomeRcmdCache.sessionContextKey = HomeRcmdCache.currentContextKey();
    if (dividerCount !== undefined) {
      HomeRcmdCache.sessionDividerCount = Math.max(0, Math.floor(dividerCount));
    }
  }

  /** O(1) 同步解析封面本地沙箱 URI，未命中直接回退原始 HTTPS 链接 */
  static resolveCover(remoteUrl: string): string {
    if (remoteUrl === '' || !isValidHttpUrl(remoteUrl) || !HomeRcmdCache.ensureInitialized()) {
      return remoteUrl;
    }
    const cachedUri: string | undefined = HomeRcmdCache.urlToUriCache.get(remoteUrl);
    if (cachedUri !== undefined) {
      return cachedUri;
    }
    const hash: string = HomeRcmdCache.hashUrl(remoteUrl);
    const fileName: string | undefined = HomeRcmdCache.hashToFileName.get(hash);
    if (fileName === undefined) {
      return remoteUrl;
    }
    try {
      const uri: string = fileUri.getUriFromPath(HomeRcmdCache.cacheDirPath + '/' + fileName);
      HomeRcmdCache.urlToUriCache.set(remoteUrl, uri);
      return uri;
    } catch (_e) {
      return remoteUrl;
    }
  }

  static isCached(remoteUrl: string): boolean {
    if (remoteUrl === '' || !isValidHttpUrl(remoteUrl) || !HomeRcmdCache.ensureInitialized()) {
      return false;
    }
    if (HomeRcmdCache.urlToUriCache.has(remoteUrl)) {
      return true;
    }
    return HomeRcmdCache.hashToFileName.has(HomeRcmdCache.hashUrl(remoteUrl));
  }

  /** 只读提取最多 maxCount 张本地已落盘的 file:// 封面 URI（供设置页开屏预览与冷启动转场零等待取图） */
  static peekCachedCoverUris(maxCount: number = 8): string[] {
    const cap: number = Math.max(1, Math.min(24, Math.floor(maxCount)));
    if (!HomeRcmdCache.ensureInitialized()) {
      return [];
    }
    const out: string[] = [];
    const seenUris: Set<string> = new Set<string>();
    const tryPushCover = (remoteUrl: string): void => {
      if (out.length >= cap || remoteUrl === '') {
        return;
      }
      const resolved: string = HomeRcmdCache.resolveCover(remoteUrl);
      if (resolved.startsWith('file://') && !seenUris.has(resolved)) {
        seenUris.add(resolved);
        out.push(resolved);
      }
    };

    for (let i = 0; i < HomeRcmdCache.sessionItems.length && out.length < cap; i++) {
      tryPushCover(HomeRcmdCache.sessionItems[i].cover);
    }
    for (let s = 0; s < HomeRcmdCache.poolSets.length && out.length < cap; s++) {
      const items: VideoCardItem[] = HomeRcmdCache.poolSets[s].items;
      for (let j = 0; j < items.length && out.length < cap; j++) {
        tryPushCover(items[j].cover);
      }
    }
    if (out.length < cap && HomeRcmdCache.cacheDirPath !== '') {
      HomeRcmdCache.hashToFileName.forEach((fileName: string) => {
        if (out.length >= cap) {
          return;
        }
        try {
          const uri: string = fileUri.getUriFromPath(HomeRcmdCache.cacheDirPath + '/' + fileName);
          if (uri.startsWith('file://') && !seenUris.has(uri)) {
            seenUris.add(uri);
            out.push(uri);
          }
        } catch (_e) {
        }
      });
    }
    return out;
  }

  /** 若本地封面文件损坏或已被系统清理，立即摘除索引以便 UI 优雅回退网络图 */
  static invalidateCover(remoteUrl: string): void {
    if (remoteUrl === '') {
      return;
    }
    HomeRcmdCache.urlToUriCache.delete(remoteUrl);
    const hash: string = HomeRcmdCache.hashUrl(remoteUrl);
    const fileName: string | undefined = HomeRcmdCache.hashToFileName.get(hash);
    if (fileName !== undefined) {
      HomeRcmdCache.hashToFileName.delete(hash);
      if (HomeRcmdCache.cacheDirPath !== '') {
        try {
          fileIo.unlinkSync(HomeRcmdCache.cacheDirPath + '/' + fileName);
        } catch (_e) {
        }
      }
    }
  }

  private static pruneInvalidSets(): boolean {
    const now: number = Date.now();
    const ctxKey: string = HomeRcmdCache.currentContextKey();
    const kept: RcmdPoolSet[] = [];
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      if (s.contextKey === ctxKey && (now - s.createdAt) <= SET_TTL_MS && s.items.length >= MIN_ITEMS_PER_SET) {
        kept.push(s);
      }
    }
    const changed: boolean = kept.length !== HomeRcmdCache.poolSets.length;
    if (changed) {
      HomeRcmdCache.poolSets = kept;
    }
    return changed;
  }

  static readySetCount(): number {
    if (!HomeRcmdCache.ensureInitialized()) {
      return 0;
    }
    const ctxKey: string = HomeRcmdCache.currentContextKey();
    const now: number = Date.now();
    let cnt: number = 0;
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      if (s.contextKey === ctxKey && (now - s.createdAt) <= SET_TTL_MS && s.items.length >= MIN_ITEMS_PER_SET) {
        cnt += 1;
      }
    }
    return cnt;
  }

  /** 校验该套推荐首屏至少有一批本地封面仍真实存在于磁盘（防御系统后台回收 cacheDir） */
  private static verifySetCoversOnDisk(items: VideoCardItem[]): boolean {
    const checkCount: number = Math.min(items.length, 6);
    let hitCount: number = 0;
    let checkedExistsOnFs: boolean = false;
    for (let i = 0; i < checkCount; i++) {
      const cov: string = items[i].cover;
      if (!isValidHttpUrl(cov)) {
        continue;
      }
      const hash: string = HomeRcmdCache.hashUrl(cov);
      const fileName: string | undefined = HomeRcmdCache.hashToFileName.get(hash);
      if (fileName === undefined) {
        continue;
      }
      if (!checkedExistsOnFs) {
        checkedExistsOnFs = true;
        try {
          if (!fileIo.accessSync(HomeRcmdCache.cacheDirPath + '/' + fileName)) {
            HomeRcmdCache.scanDiskFiles();
            return false;
          }
        } catch (_e) {
          HomeRcmdCache.scanDiskFiles();
          return false;
        }
      }
      hitCount += 1;
    }
    return hitCount >= Math.min(3, checkCount);
  }

  /**
   * 从本地缓存池按 FIFO 取出一套就绪推荐：
   * - 自动过滤过期与上下文不匹配套组；
   * - 消费前实时套用 HomeFilterEngine（确保最新黑名单/屏蔽词即时生效）并剔除 excludeKeys；
   * - minSetsToKeep 可为下次冷启动/下拉刷新预留套数（加载更多传 1，冷启动与下拉刷新传 0）；
   * - desiredCount > 0 时按指定条数精准切片消费，未消费的余量转入内存 carryoverItems，避免浪费预缓存视频与封面。
   */
  static consumeNextSet(
    excludeKeys?: Set<string>,
    minSetsToKeep: number = 0,
    desiredCount: number = 0
  ): VideoCardItem[] | null {
    if (!HomeRcmdCache.ensureInitialized()) {
      return null;
    }
    const pruned: boolean = HomeRcmdCache.pruneInvalidSets();
    const ctxKey: string = HomeRcmdCache.currentContextKey();
    if (HomeRcmdCache.carryoverContextKey !== ctxKey) {
      HomeRcmdCache.carryoverItems = [];
      HomeRcmdCache.carryoverContextKey = '';
    }
    WatchProgressSync.syncCloudHistoryForDedup();
    const authId: string = BiliHttp.authIdentityTag();
    const recentSeen: Set<string> = PrefsStore.getRecentSeenKeys('rcmd', authId);
    const watchedKeys: Set<string> = PrefsStore.getWatchedKeys(authId);

    if (desiredCount > 0) {
      const safeTarget: number = Math.max(2, Math.min(MAX_ITEMS_PER_SET, Math.floor(desiredCount)));
      let mutated: boolean = pruned;
      const pickedRaw: VideoCardItem[] = [];
      const nextCarryover: VideoCardItem[] = [];
      const localSeen: Set<string> = new Set<string>();

      const drainBatch = (rawItems: VideoCardItem[]): void => {
        const filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(rawItems, 'rcmd');
        const eligible: VideoCardItem[] = [];
        const batchKeys: Set<string> = new Set<string>();
        for (let i = 0; i < filtered.length; i++) {
          const it: VideoCardItem = filtered[i];
          const k: string = itemDedupKey(it);
          if (localSeen.has(k) || batchKeys.has(k)) {
            continue;
          }
          if (excludeKeys !== undefined && excludeKeys.has(k)) {
            continue;
          }
          if (recentSeen.has(k) || watchedKeys.has(k)) {
            continue;
          }
          batchKeys.add(k);
          eligible.push(it);
        }
        if (eligible.length === 0 || !HomeRcmdCache.verifySetCoversOnDisk(eligible)) {
          return;
        }
        for (let i = 0; i < eligible.length; i++) {
          const it: VideoCardItem = eligible[i];
          const k: string = itemDedupKey(it);
          localSeen.add(k);
          if (pickedRaw.length < safeTarget) {
            pickedRaw.push(it);
          } else if (nextCarryover.length < MAX_ITEMS_PER_SET) {
            nextCarryover.push(it);
          }
        }
      };

      if (HomeRcmdCache.carryoverItems.length > 0) {
        const prevCarry: VideoCardItem[] = HomeRcmdCache.carryoverItems;
        HomeRcmdCache.carryoverItems = [];
        drainBatch(prevCarry);
      }

      while (pickedRaw.length < safeTarget && HomeRcmdCache.poolSets.length > minSetsToKeep) {
        const candidate: RcmdPoolSet | undefined = HomeRcmdCache.poolSets.shift();
        mutated = true;
        if (candidate === undefined) {
          break;
        }
        drainBatch(candidate.items);
      }

      if (pickedRaw.length >= safeTarget) {
        HomeRcmdCache.batchSeq += 1;
        const seq: number = HomeRcmdCache.batchSeq;
        const sliced: VideoCardItem[] = [];
        for (let i = 0; i < safeTarget; i++) {
          const it: VideoCardItem = pickedRaw[i];
          const k: string = itemDedupKey(it);
          const newId: string = 'rcmd_p_' + String(seq) + '_' + k + '_' + String(i);
          sliced.push(cloneVideoCard(it, newId));
        }
        HomeRcmdCache.carryoverItems = nextCarryover;
        HomeRcmdCache.carryoverContextKey = nextCarryover.length > 0 ? ctxKey : '';
        HomeRcmdCache.lastConsumedItems = sliced.slice();
        if (mutated) {
          HomeRcmdCache.schedulePersistAndPrune();
        }
        DiagLog.record(
          'CACHE',
          'RCMD_POOL hit items=' + String(sliced.length) +
            ' remain=' + String(HomeRcmdCache.poolSets.length) +
            ' carry=' + String(nextCarryover.length)
        );
        return sliced;
      }

      // 池中余量不足以凑齐整批时保留已取出的候选回退网络拉取，避免丢失已下载封面的推荐项
      const restored: VideoCardItem[] = pickedRaw.concat(nextCarryover).slice(0, MAX_ITEMS_PER_SET);
      HomeRcmdCache.carryoverItems = restored;
      HomeRcmdCache.carryoverContextKey = restored.length > 0 ? ctxKey : '';
      if (mutated) {
        HomeRcmdCache.schedulePersistAndPrune();
      }
      return null;
    }

    if (HomeRcmdCache.poolSets.length <= minSetsToKeep) {
      if (pruned) {
        HomeRcmdCache.schedulePersistAndPrune();
      }
      return null;
    }

    let consumed: VideoCardItem[] | null = null;
    let mutated: boolean = pruned;

    while (HomeRcmdCache.poolSets.length > minSetsToKeep) {
      const candidate: RcmdPoolSet | undefined = HomeRcmdCache.poolSets.shift();
      mutated = true;
      if (candidate === undefined) {
        break;
      }
      const filtered: VideoCardItem[] = HomeFilterEngine.filterVideosForScope(candidate.items, 'rcmd');
      const deduped: VideoCardItem[] = [];
      const localSeen: Set<string> = new Set<string>();
      HomeRcmdCache.batchSeq += 1;
      const seq: number = HomeRcmdCache.batchSeq;
      for (let i = 0; i < filtered.length; i++) {
        const it: VideoCardItem = filtered[i];
        const k: string = itemDedupKey(it);
        if (localSeen.has(k)) {
          continue;
        }
        if (excludeKeys !== undefined && excludeKeys.has(k)) {
          continue;
        }
        if (recentSeen.has(k) || watchedKeys.has(k)) {
          continue;
        }
        localSeen.add(k);
        const newId: string = 'rcmd_p_' + String(seq) + '_' + k + '_' + String(deduped.length);
        deduped.push(cloneVideoCard(it, newId));
      }
      if (deduped.length >= MIN_ITEMS_PER_SET && HomeRcmdCache.verifySetCoversOnDisk(deduped)) {
        consumed = deduped;
        HomeRcmdCache.lastConsumedItems = deduped.slice();
        break;
      }
    }

    if (mutated) {
      HomeRcmdCache.schedulePersistAndPrune();
    }
    if (consumed !== null) {
      DiagLog.record(
        'CACHE',
        'RCMD_POOL hit items=' + String(consumed.length) + ' remain=' + String(HomeRcmdCache.poolSets.length)
      );
    }
    return consumed;
  }

  /** 拉黑 UP 主后立即从当前会话与待用缓存套组中剔除其视频 */
  static removeByOwnerMid(mid: number): void {
    if (mid <= 0) {
      return;
    }
    if (HomeRcmdCache.sessionItems.length > 0) {
      HomeRcmdCache.sessionItems = HomeRcmdCache.sessionItems.filter((v: VideoCardItem) => v.ownerMid !== mid);
    }
    if (HomeRcmdCache.lastConsumedItems.length > 0) {
      HomeRcmdCache.lastConsumedItems = HomeRcmdCache.lastConsumedItems.filter((v: VideoCardItem) => v.ownerMid !== mid);
    }
    if (HomeRcmdCache.carryoverItems.length > 0) {
      HomeRcmdCache.carryoverItems = HomeRcmdCache.carryoverItems.filter((v: VideoCardItem) => v.ownerMid !== mid);
    }
    let changed: boolean = false;
    const nextSets: RcmdPoolSet[] = [];
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      const kept: VideoCardItem[] = s.items.filter((v: VideoCardItem) => v.ownerMid !== mid);
      if (kept.length !== s.items.length) {
        changed = true;
      }
      if (kept.length >= MIN_ITEMS_PER_SET) {
        nextSets.push({
          id: s.id,
          createdAt: s.createdAt,
          contextKey: s.contextKey,
          items: kept
        });
      } else {
        changed = true;
      }
    }
    if (changed) {
      HomeRcmdCache.poolSets = nextSets;
      HomeRcmdCache.schedulePersistAndPrune();
    }
  }

  /** 标记视频「不感兴趣」后立即从当前会话与待用缓存套组中剔除 */
  static removeByVideoKey(key: string): void {
    const clean: string = key.trim();
    if (clean === '') {
      return;
    }
    const keepItem = (v: VideoCardItem): boolean => PrefsStore.videoFeedbackKey(v) !== clean;
    if (HomeRcmdCache.sessionItems.length > 0) {
      HomeRcmdCache.sessionItems = HomeRcmdCache.sessionItems.filter(keepItem);
    }
    if (HomeRcmdCache.lastConsumedItems.length > 0) {
      HomeRcmdCache.lastConsumedItems = HomeRcmdCache.lastConsumedItems.filter(keepItem);
    }
    if (HomeRcmdCache.carryoverItems.length > 0) {
      HomeRcmdCache.carryoverItems = HomeRcmdCache.carryoverItems.filter(keepItem);
    }
    let changed: boolean = false;
    const nextSets: RcmdPoolSet[] = [];
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      const kept: VideoCardItem[] = s.items.filter(keepItem);
      if (kept.length !== s.items.length) {
        changed = true;
      }
      if (kept.length >= MIN_ITEMS_PER_SET) {
        nextSets.push({
          id: s.id,
          createdAt: s.createdAt,
          contextKey: s.contextKey,
          items: kept
        });
      } else {
        changed = true;
      }
    }
    if (changed) {
      HomeRcmdCache.poolSets = nextSets;
      HomeRcmdCache.schedulePersistAndPrune();
    }
  }

  /** 将已观看视频键集合立即从待消费预缓存池与余量队列剔除（不扰动当前在屏会话），杜绝下次刷新刷回已看视频 */
  static pruneWatchedKeys(watchedKeys: Set<string>): void {
    if (watchedKeys.size === 0) {
      return;
    }
    const keepUnwatched = (v: VideoCardItem): boolean => !watchedKeys.has(itemDedupKey(v));
    if (HomeRcmdCache.carryoverItems.length > 0) {
      HomeRcmdCache.carryoverItems = HomeRcmdCache.carryoverItems.filter(keepUnwatched);
    }
    if (HomeRcmdCache.poolSets.length === 0) {
      return;
    }
    let changed: boolean = false;
    const nextSets: RcmdPoolSet[] = [];
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      const kept: VideoCardItem[] = s.items.filter(keepUnwatched);
      if (kept.length !== s.items.length) {
        changed = true;
      }
      if (kept.length >= MIN_ITEMS_PER_SET) {
        nextSets.push({
          id: s.id,
          createdAt: s.createdAt,
          contextKey: s.contextKey,
          items: kept
        });
      } else {
        changed = true;
      }
    }
    if (changed) {
      HomeRcmdCache.poolSets = nextSets;
      HomeRcmdCache.schedulePersistAndPrune();
    }
  }

  /** 屏蔽分区后立即从当前会话与待用缓存套组中剔除对应分区视频 */
  static removeByZone(zone: string): void {
    const low: string = zone.trim().toLowerCase();
    if (low === '') {
      return;
    }
    const keepItem = (v: VideoCardItem): boolean => v.isLive || v.tname.trim().toLowerCase().indexOf(low) < 0;
    if (HomeRcmdCache.sessionItems.length > 0) {
      HomeRcmdCache.sessionItems = HomeRcmdCache.sessionItems.filter(keepItem);
    }
    if (HomeRcmdCache.lastConsumedItems.length > 0) {
      HomeRcmdCache.lastConsumedItems = HomeRcmdCache.lastConsumedItems.filter(keepItem);
    }
    if (HomeRcmdCache.carryoverItems.length > 0) {
      HomeRcmdCache.carryoverItems = HomeRcmdCache.carryoverItems.filter(keepItem);
    }
    let changed: boolean = false;
    const nextSets: RcmdPoolSet[] = [];
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      const s: RcmdPoolSet = HomeRcmdCache.poolSets[i];
      const kept: VideoCardItem[] = s.items.filter(keepItem);
      if (kept.length !== s.items.length) {
        changed = true;
      }
      if (kept.length >= MIN_ITEMS_PER_SET) {
        nextSets.push({
          id: s.id,
          createdAt: s.createdAt,
          contextKey: s.contextKey,
          items: kept
        });
      } else {
        changed = true;
      }
    }
    if (changed) {
      HomeRcmdCache.poolSets = nextSets;
      HomeRcmdCache.schedulePersistAndPrune();
    }
  }

  /** 账号切换、推荐源变更或登出时清理旧上下文缓存并重置推荐会话状态 */
  static onContextChanged(): void {
    HomeRcmdCache.generation += 1;
    HomeRcmdCache.nextFreshIdx = 1;
    HomeRcmdCache.sessionItems = [];
    HomeRcmdCache.sessionContextKey = '';
    HomeRcmdCache.sessionDividerCount = 0;
    HomeRcmdCache.lastConsumedItems = [];
    HomeRcmdCache.carryoverItems = [];
    HomeRcmdCache.carryoverContextKey = '';
    BiliFeedApi.resetRcmdSession();
    FollowedUpLabel.syncAccountScope(BiliHttp.authIdentityTag());
    const changed: boolean = HomeRcmdCache.pruneInvalidSets();
    if (changed) {
      HomeRcmdCache.schedulePersistAndPrune();
    }
  }

  private static targetPoolSize(isCellular: boolean = NetUtil.isCellular()): number {
    if (!isCellular) {
      return MAX_POOL_SETS_WIFI;
    }
    return PrefsStore.settings().dataSaverReadMode ? 0 : MAX_POOL_SETS_CELL;
  }

  /** 下载单张封面并原子落盘至 cacheDir/rcmd_covers/<md5>.<ext> */
  private static async downloadCoverToDisk(url: string, expectedGen: number): Promise<boolean> {
    if (!isValidHttpUrl(url) || expectedGen !== HomeRcmdCache.generation) {
      return false;
    }
    if (!HomeRcmdCache.ensureDirExists()) {
      return false;
    }
    const hash: string = HomeRcmdCache.hashUrl(url);
    if (HomeRcmdCache.hashToFileName.has(hash)) {
      return true;
    }
    const inflight: Promise<boolean> | undefined = HomeRcmdCache.inflightDownloads.get(hash);
    if (inflight !== undefined) {
      return inflight;
    }
    const task: Promise<boolean> = (async (): Promise<boolean> => {
      let file: fileIo.File | null = null;
      let tmpPath: string = '';
      try {
        const res: HttpBytesResult = await BiliHttp.getBytes(url, {
          '__guest__': '1',
          'accept': 'image/webp,image/png,image/jpeg,image/*,*/*;q=0.8'
        });
        if (expectedGen !== HomeRcmdCache.generation || !res.ok || res.data === null) {
          return false;
        }
        const byteLen: number = res.data.byteLength;
        if (byteLen < MIN_COVER_BYTES || byteLen > MAX_COVER_BYTES) {
          return false;
        }
        const ext: string = sniffImageExt(res.data, res.headers['content-type'] ?? '');
        if (ext === '') {
          return false;
        }
        if (!HomeRcmdCache.ensureDirExists() || expectedGen !== HomeRcmdCache.generation) {
          return false;
        }
        const fileName: string = hash + '.' + ext;
        const finalPath: string = HomeRcmdCache.cacheDirPath + '/' + fileName;
        tmpPath = finalPath + '.' + String(Date.now()) + '.tmp';
        file = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
        await fileIo.write(file.fd, res.data);
        await fileIo.close(file.fd);
        file = null;
        if (expectedGen !== HomeRcmdCache.generation) {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_ue) {
          }
          return false;
        }
        await fileIo.rename(tmpPath, finalPath);
        tmpPath = '';
        HomeRcmdCache.hashToFileName.set(hash, fileName);
        try {
          HomeRcmdCache.urlToUriCache.set(url, fileUri.getUriFromPath(finalPath));
        } catch (_fe) {
        }
        return true;
      } catch (_e) {
        if (file !== null) {
          try {
            await fileIo.close(file.fd);
          } catch (_ce) {
          }
        }
        if (tmpPath !== '') {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_ue) {
          }
        }
        return false;
      } finally {
        HomeRcmdCache.inflightDownloads.delete(hash);
      }
    })();
    HomeRcmdCache.inflightDownloads.set(hash, task);
    return task;
  }

  /** 以受控并发批量下载一组 URL 到封面磁盘缓存，返回成功数量（后台任务滑动期间自动让行） */
  private static async downloadUrlsWithLimit(
    urls: string[],
    expectedGen: number,
    concurrency: number = DOWNLOAD_CONCURRENCY,
    pauseOnScroll: boolean = true,
    allowCellularCovers: boolean = false
  ): Promise<number> {
    if (urls.length === 0) {
      return 0;
    }
    const unique: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (isValidHttpUrl(u) && !seen.has(u)) {
        seen.add(u);
        unique.push(u);
      }
    }
    if (unique.length === 0) {
      return 0;
    }
    let cursor: number = 0;
    let okCount: number = 0;
    const workerCount: number = Math.min(Math.max(1, concurrency), unique.length);
    const workers: Array<Promise<void>> = [];
    for (let w = 0; w < workerCount; w++) {
      workers.push((async (): Promise<void> => {
        while (cursor < unique.length && expectedGen === HomeRcmdCache.generation) {
          if (pauseOnScroll && HomeRcmdCache.isUserScrolling()) {
            HomeRcmdCache.refillDeferredByScroll = true;
            break;
          }
          if (HomeRcmdCache.isAnimationPriorityBusy()) {
            await HomeRcmdCache.yieldIfAnimationBusy(expectedGen);
            if (expectedGen !== HomeRcmdCache.generation || cursor >= unique.length) {
              break;
            }
            if (pauseOnScroll && HomeRcmdCache.isUserScrolling()) {
              HomeRcmdCache.refillDeferredByScroll = true;
              break;
            }
          }
          // 仅蜂窝补池任务可继续下载封面，切网后不接续 Wi-Fi 大批量任务、头像或额外补图。
          if (NetUtil.isCellular() && (!allowCellularCovers || PrefsStore.settings().dataSaverReadMode)) {
            break;
          }
          const idx: number = cursor;
          cursor += 1;
          const ok: boolean = await HomeRcmdCache.downloadCoverToDisk(unique[idx], expectedGen);
          if (ok) {
            okCount += 1;
          }
        }
      })());
    }
    await Promise.all(workers);
    return okCount;
  }

  private static rememberRecentPrefetchHash(url: string): void {
    const hash: string = HomeRcmdCache.hashUrl(url);
    const existingIdx: number = HomeRcmdCache.recentPrefetchHashes.indexOf(hash);
    if (existingIdx >= 0) {
      HomeRcmdCache.recentPrefetchHashes.splice(existingIdx, 1);
    }
    HomeRcmdCache.recentPrefetchHashes.push(hash);
    if (HomeRcmdCache.recentPrefetchHashes.length > MAX_RECENT_PREFETCH_HASHES) {
      HomeRcmdCache.recentPrefetchHashes.splice(0, HomeRcmdCache.recentPrefetchHashes.length - MAX_RECENT_PREFETCH_HASHES);
    }
  }

  /**
   * 首页下拉刷新首屏封面预热：
   * 在 Refresh 指示器尚未收起前并发预拉取首屏前 maxCount 张未命中封面并落盘，
   * 使切入新列表时本地封面可直接同步解码上屏，消除“先闪整屏灰块再逐张蹦图”的闪烁现象；
   * 严格设超时上限，弱网下绝不阻塞刷新完成。
   */
  static async prefetchCoversForRefresh(
    items: VideoCardItem[],
    maxCount: number = 12,
    timeoutMs: number = 950
  ): Promise<void> {
    if (items.length === 0 || !HomeRcmdCache.ensureInitialized()) {
      return;
    }
    if (NetUtil.isCellular()) {
      return;
    }
    const urls: string[] = [];
    const limit: number = Math.min(items.length, Math.max(1, maxCount));
    for (let i = 0; i < limit; i++) {
      const cov: string = items[i].cover;
      if (isValidHttpUrl(cov)) {
        HomeRcmdCache.rememberRecentPrefetchHash(cov);
        if (!HomeRcmdCache.isCached(cov)) {
          urls.push(cov);
        }
      }
    }
    if (urls.length === 0) {
      return;
    }
    const gen: number = HomeRcmdCache.generation;
    const dlTask: Promise<void> = HomeRcmdCache.downloadUrlsWithLimit(urls, gen, REFRESH_PREFETCH_CONCURRENCY, false)
      .then(() => {
      })
      .catch(() => {
      });
    let timerId: number = -1;
    const timeoutTask: Promise<void> = new Promise<void>((resolve: () => void) => {
      timerId = setTimeout(() => {
        timerId = -1;
        resolve();
      }, Math.max(200, timeoutMs));
    });
    await Promise.race([dlTask, timeoutTask]);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
  }

  /** 后台缓存当前展示列表的封面（供离线兜底、保留上次推荐与主题切换秒出使用） */
  static cacheItemsCoversInBackground(items: VideoCardItem[]): void {
    if (items.length === 0 || !HomeRcmdCache.ensureInitialized()) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (NetUtil.isCellular()) {
      return;
    }
    const gen: number = HomeRcmdCache.generation;
    const includeFace: boolean = cfg.homeLayout === 'large';
    const urls: string[] = [];
    const limit: number = Math.min(items.length, MAX_ITEMS_PER_SET);
    for (let i = 0; i < limit; i++) {
      const cov: string = items[i].cover;
      if (isValidHttpUrl(cov) && !HomeRcmdCache.isCached(cov)) {
        urls.push(cov);
      }
      if (includeFace) {
        const face: string = items[i].ownerFace;
        if (isValidHttpUrl(face) && !HomeRcmdCache.isCached(face)) {
          urls.push(face);
        }
      }
    }
    if (urls.length === 0) {
      return;
    }
    setTimeout(() => {
      if (gen !== HomeRcmdCache.generation || HomeRcmdCache.isUserScrolling()) {
        return;
      }
      void HomeRcmdCache.downloadUrlsWithLimit(urls, gen);
    }, 480);
  }

  /** 收集当前屏幕、最近消费批次、缓存池、持久化近期曝光与 30 天已看记录中的全部去重键 */
  private static collectActiveDedupKeys(extraItems?: VideoCardItem[]): Set<string> {
    const authId: string = BiliHttp.authIdentityTag();
    const seen: Set<string> = PrefsStore.getRecentSeenKeys('rcmd', authId);
    const watched: Set<string> = PrefsStore.getWatchedKeys(authId);
    watched.forEach((wk: string) => {
      seen.add(wk);
    });
    const addList = (arr: VideoCardItem[]): void => {
      for (let i = 0; i < arr.length; i++) {
        seen.add(itemDedupKey(arr[i]));
      }
    };
    if (extraItems !== undefined) {
      addList(extraItems);
    }
    addList(HomeRcmdCache.sessionItems);
    addList(HomeRcmdCache.lastConsumedItems);
    addList(HomeRcmdCache.carryoverItems);
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      addList(HomeRcmdCache.poolSets[i].items);
    }
    return seen;
  }

  /** 异步清理磁盘中已不再被当前展示/快照/预缓存池引用的孤儿封面文件，严控磁盘占用且不阻塞 UI 主线程 */
  private static async pruneOrphanCoverFilesAsync(expectedGen: number): Promise<void> {
    if (HomeRcmdCache.cacheDirPath === '' || !HomeRcmdCache.ensureInitialized() || expectedGen !== HomeRcmdCache.generation) {
      return;
    }
    const keepHashes: Set<string> = new Set<string>();
    const markList = (arr: VideoCardItem[]): void => {
      for (let i = 0; i < arr.length; i++) {
        if (isValidHttpUrl(arr[i].cover)) {
          keepHashes.add(HomeRcmdCache.hashUrl(arr[i].cover));
        }
        if (isValidHttpUrl(arr[i].ownerFace)) {
          keepHashes.add(HomeRcmdCache.hashUrl(arr[i].ownerFace));
        }
      }
    };
    markList(HomeRcmdCache.sessionItems);
    markList(HomeRcmdCache.lastConsumedItems);
    markList(HomeRcmdCache.carryoverItems);
    markList(HomeRcmdCache.pendingRefillItems);
    markList(PrefsStore.loadHomeSnapshot());
    for (let i = 0; i < HomeRcmdCache.poolSets.length; i++) {
      markList(HomeRcmdCache.poolSets[i].items);
    }
    for (let i = 0; i < HomeRcmdCache.recentPrefetchHashes.length; i++) {
      keepHashes.add(HomeRcmdCache.recentPrefetchHashes[i]);
    }

    const toDeleteHashes: string[] = [];
    const toDeleteFiles: string[] = [];
    HomeRcmdCache.hashToFileName.forEach((fileName: string, hash: string) => {
      if (!keepHashes.has(hash) && !HomeRcmdCache.inflightDownloads.has(hash)) {
        toDeleteHashes.push(hash);
        toDeleteFiles.push(HomeRcmdCache.cacheDirPath + '/' + fileName);
      }
    });
    if (toDeleteHashes.length === 0) {
      return;
    }
    const removedSet: Set<string> = new Set<string>(toDeleteHashes);
    for (let i = 0; i < toDeleteHashes.length; i++) {
      HomeRcmdCache.hashToFileName.delete(toDeleteHashes[i]);
    }
    // 精准剔除失效 URI 缓存，避免整表清空引发后续封面重复哈希解析
    const staleUrls: string[] = [];
    HomeRcmdCache.urlToUriCache.forEach((_uri: string, url: string) => {
      if (removedSet.has(HomeRcmdCache.hashUrl(url))) {
        staleUrls.push(url);
      }
    });
    for (let i = 0; i < staleUrls.length; i++) {
      HomeRcmdCache.urlToUriCache.delete(staleUrls[i]);
    }
    for (let i = 0; i < toDeleteFiles.length; i++) {
      if (expectedGen !== HomeRcmdCache.generation) {
        break;
      }
      try {
        await fileIo.unlink(toDeleteFiles[i]);
      } catch (_e) {
      }
    }
  }

  /** 延时调度后台预加载，将多套推荐及封面补齐至目标套数（Wi-Fi 4 套，蜂窝 2 套各 20 张，省流阅读时蜂窝不补池）；滑动期间自动让行 */
  static scheduleRefill(pageSize: number = 20, currentItems?: VideoCardItem[], immediate: boolean = false): void {
    if (!HomeRcmdCache.ensureInitialized()) {
      return;
    }
    HomeRcmdCache.refillPageSize = Math.max(TARGET_ITEMS_PER_SET, Math.min(MAX_ITEMS_PER_SET, pageSize));
    if (currentItems !== undefined && currentItems.length > 0) {
      HomeRcmdCache.setSessionItems(currentItems);
    }
    const target: number = HomeRcmdCache.targetPoolSize();
    if (target <= 0) {
      return;
    }
    if (HomeRcmdCache.userScrolling) {
      HomeRcmdCache.refillDeferredByScroll = true;
      return;
    }
    if (HomeRcmdCache.refillRunning) {
      HomeRcmdCache.refillQueued = true;
      return;
    }
    if (HomeRcmdCache.readySetCount() >= target) {
      return;
    }
    if (HomeRcmdCache.refillTimer >= 0) {
      clearTimeout(HomeRcmdCache.refillTimer);
    }
    const gen: number = HomeRcmdCache.generation;
    const delay: number = immediate ? REFILL_IMMEDIATE_DELAY_MS : REFILL_DELAY_MS;
    HomeRcmdCache.refillTimer = setTimeout(() => {
      HomeRcmdCache.refillTimer = -1;
      if (gen !== HomeRcmdCache.generation) {
        return;
      }
      if (HomeRcmdCache.userScrolling) {
        HomeRcmdCache.refillDeferredByScroll = true;
        return;
      }
      if (HomeRcmdCache.isPlayerRouteActive()) {
        HomeRcmdCache.refillDeferredByPlayer = true;
        return;
      }
      if (HomeRcmdCache.isAnimationPriorityBusy()) {
        HomeRcmdCache.refillDeferredByMotion = true;
        return;
      }
      void HomeRcmdCache.runRefillLoop();
    }, delay);
  }

  /** 前台恢复时轻量检查：若当前缓存套数不足则补齐 */
  static scheduleRefillIfLow(): void {
    if (!HomeRcmdCache.ensureInitialized()) {
      return;
    }
    if (HomeRcmdCache.readySetCount() < HomeRcmdCache.targetPoolSize()) {
      HomeRcmdCache.scheduleRefill(HomeRcmdCache.refillPageSize);
    }
  }

  private static async runRefillLoop(): Promise<void> {
    if (HomeRcmdCache.refillRunning) {
      HomeRcmdCache.refillQueued = true;
      return;
    }
    HomeRcmdCache.refillRunning = true;
    try {
      let rounds: number = 0;
      while (rounds < 2) {
        rounds += 1;
        HomeRcmdCache.refillQueued = false;
        const myGen: number = HomeRcmdCache.generation;
        const myCtxKey: string = HomeRcmdCache.currentContextKey();
        const cellularPool: boolean = NetUtil.isCellular();
        const target: number = HomeRcmdCache.targetPoolSize(cellularPool);
        if (target <= 0) {
          break;
        }
        HomeRcmdCache.pruneInvalidSets();
        const maxAttempts: number = target + 2;
        let attempts: number = 0;

        while (HomeRcmdCache.poolSets.length < target && attempts < maxAttempts &&
          HomeRcmdCache.targetPoolSize() >= target) {
          if (myGen !== HomeRcmdCache.generation || HomeRcmdCache.currentContextKey() !== myCtxKey) {
            break;
          }
          if (HomeRcmdCache.userScrolling) {
            HomeRcmdCache.refillDeferredByScroll = true;
            break;
          }
          if (HomeRcmdCache.isPlayerRouteActive()) {
            HomeRcmdCache.refillDeferredByPlayer = true;
            break;
          }
          if (HomeRcmdCache.isAnimationPriorityBusy()) {
            HomeRcmdCache.refillDeferredByMotion = true;
            break;
          }
          attempts += 1;
          const idx: number = HomeRcmdCache.nextFreshIndex();
          // 蜂窝仅预备 2 组各 20 张封面，不随用户设置的刷新条数放大。
          const targetPerSet: number = cellularPool ? TARGET_ITEMS_PER_SET : HomeRcmdCache.refillPageSize;
          const activeKeys: Set<string> = HomeRcmdCache.collectActiveDedupKeys();
          const res: FeedResult = await BiliFeedApi.fetchRecommend(idx, targetPerSet, false, activeKeys);
          if (myGen !== HomeRcmdCache.generation || HomeRcmdCache.currentContextKey() !== myCtxKey) {
            break;
          }
          if (res.degradedToGuest === true) {
            // 登录态退化为游客热门流时严禁写入 72 小时预缓存池，防止污染后续推荐
            DiagLog.record('CACHE', 'RCMD_POOL skip_degraded_guest');
            break;
          }
          if (res.items.length === 0) {
            break;
          }

          const uniqueItems: VideoCardItem[] = [];
          const appendUnique = (src: VideoCardItem[]): void => {
            for (let i = 0; i < src.length && uniqueItems.length < MAX_ITEMS_PER_SET; i++) {
              const it: VideoCardItem = src[i];
              const k: string = itemDedupKey(it);
              if (!activeKeys.has(k)) {
                activeKeys.add(k);
                uniqueItems.push(it);
              }
            }
          };
          appendUnique(res.items);

          // 若去重后不足 20 个，补拉一轮凑齐整套 20 个视频缓存
          if (uniqueItems.length < targetPerSet && HomeRcmdCache.targetPoolSize() >= target &&
            myGen === HomeRcmdCache.generation && HomeRcmdCache.currentContextKey() === myCtxKey) {
            const topUpIdx: number = HomeRcmdCache.nextFreshIndex();
            const topUpRes: FeedResult = await BiliFeedApi.fetchRecommend(topUpIdx, targetPerSet, false, activeKeys);
            if (myGen !== HomeRcmdCache.generation || HomeRcmdCache.currentContextKey() !== myCtxKey) {
              break;
            }
            if (topUpRes.degradedToGuest !== true && topUpRes.items.length > 0) {
              appendUnique(topUpRes.items);
            }
          }
          if (uniqueItems.length < MIN_ITEMS_PER_SET) {
            continue;
          }
          const finalSetItems: VideoCardItem[] = uniqueItems.slice(0, targetPerSet);

          HomeRcmdCache.pendingRefillItems = finalSetItems;
          const includeFace: boolean = !cellularPool && PrefsStore.settings().homeLayout === 'large';
          const coverUrls: string[] = [];
          for (let i = 0; i < finalSetItems.length; i++) {
            if (isValidHttpUrl(finalSetItems[i].cover)) {
              coverUrls.push(finalSetItems[i].cover);
            }
          }
          const okCovers: number = await HomeRcmdCache.downloadUrlsWithLimit(
            coverUrls, myGen, DOWNLOAD_CONCURRENCY, true, cellularPool
          );
          if (myGen !== HomeRcmdCache.generation || HomeRcmdCache.currentContextKey() !== myCtxKey) {
            HomeRcmdCache.pendingRefillItems = [];
            break;
          }
          if (includeFace && okCovers > 0) {
            const faceUrls: string[] = [];
            for (let i = 0; i < finalSetItems.length; i++) {
              if (isValidHttpUrl(finalSetItems[i].ownerFace)) {
                faceUrls.push(finalSetItems[i].ownerFace);
              }
            }
            if (faceUrls.length > 0) {
              await HomeRcmdCache.downloadUrlsWithLimit(faceUrls, myGen);
            }
          }
          if (myGen !== HomeRcmdCache.generation || HomeRcmdCache.currentContextKey() !== myCtxKey) {
            HomeRcmdCache.pendingRefillItems = [];
            break;
          }

          const minCoversNeeded: number = Math.min(4, coverUrls.length);
          if (okCovers < minCoversNeeded) {
            // 图床不可达或离线时停止继续请求
            HomeRcmdCache.pendingRefillItems = [];
            break;
          }

          HomeRcmdCache.poolSets.push({
            id: 'set_' + String(Date.now()) + '_' + String(idx),
            createdAt: Date.now(),
            contextKey: myCtxKey,
            items: finalSetItems
          });
          HomeRcmdCache.pendingRefillItems = [];
          await HomeRcmdCache.yieldIfAnimationBusy(myGen);
          if (myGen !== HomeRcmdCache.generation) {
            break;
          }
          if (HomeRcmdCache.isPlayerRouteActive()) {
            HomeRcmdCache.persistDeferredByPlayer = true;
            HomeRcmdCache.refillDeferredByPlayer = true;
            break;
          }
          await HomeRcmdCache.pruneOrphanCoverFilesAsync(myGen);
          await HomeRcmdCache.persistIndexAsync(myGen);
          DiagLog.record(
            'CACHE',
            'RCMD_POOL preloaded sets=' + String(HomeRcmdCache.poolSets.length) + '/' + String(target) +
              ' covers=' + String(okCovers) + '/' + String(coverUrls.length)
          );
        }

        if (!HomeRcmdCache.refillQueued) {
          break;
        }
      }
    } catch (_e) {
    } finally {
      HomeRcmdCache.pendingRefillItems = [];
      HomeRcmdCache.refillRunning = false;
    }
  }

  /** 清空全部多套推荐缓存、内存映射与封面磁盘目录（由设置页「清除缓存」联动触发） */
  static clearAll(): void {
    HomeRcmdCache.generation += 1;
    HomeRcmdCache.nextFreshIdx = 1;
    if (HomeRcmdCache.refillTimer >= 0) {
      clearTimeout(HomeRcmdCache.refillTimer);
      HomeRcmdCache.refillTimer = -1;
    }
    if (HomeRcmdCache.scrollIdleTimer >= 0) {
      clearTimeout(HomeRcmdCache.scrollIdleTimer);
      HomeRcmdCache.scrollIdleTimer = -1;
    }
    HomeRcmdCache.userScrolling = false;
    HomeRcmdCache.persistDeferredByScroll = false;
    HomeRcmdCache.refillDeferredByScroll = false;
    HomeRcmdCache.refillQueued = false;
    HomeRcmdCache.poolSets = [];
    HomeRcmdCache.sessionItems = [];
    HomeRcmdCache.sessionContextKey = '';
    HomeRcmdCache.sessionDividerCount = 0;
    HomeRcmdCache.lastConsumedItems = [];
    HomeRcmdCache.carryoverItems = [];
    HomeRcmdCache.carryoverContextKey = '';
    HomeRcmdCache.pendingRefillItems = [];
    HomeRcmdCache.hashToFileName.clear();
    HomeRcmdCache.urlToHashCache.clear();
    HomeRcmdCache.urlToUriCache.clear();
    HomeRcmdCache.inflightDownloads.clear();
    HomeRcmdCache.recentPrefetchHashes = [];
    BiliFeedApi.resetRcmdSession();
    PrefsStore.clearRecentSeen();
    if (HomeRcmdCache.cacheDirPath !== '') {
      try {
        if (fileIo.accessSync(HomeRcmdCache.cacheDirPath)) {
          const entries: string[] = fileIo.listFileSync(HomeRcmdCache.cacheDirPath);
          for (let i = 0; i < entries.length; i++) {
            try {
              fileIo.unlinkSync(HomeRcmdCache.cacheDirPath + '/' + entries[i]);
            } catch (_ue) {
            }
          }
          try {
            fileIo.rmdirSync(HomeRcmdCache.cacheDirPath);
          } catch (_re) {
          }
        }
      } catch (_e) {
      }
    }
  }
}
