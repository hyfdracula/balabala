import { SafeArea } from '../../common/SafeArea';
import { shouldWarmAvPlayerDuringTouchPrewarm } from '../../common/ScrollPerfRules';
import { LivePlayInfo, PlayStreamBundle, VideoDetailModel, VideoStreamTrack } from '../../common/Types';
import { BiliLiveApi } from '../api/BiliLiveApi';
import { BiliVideoApi, isDolbyVisionQuality, isDolbyVisionTrack, isHdrQuality, isHdrTrack } from '../api/BiliVideoApi';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { AvPlayerController } from './AvPlayerController';
import {
  computeAudioPrewarmEnd,
  computeTrackSidxEnd,
  computeVideoPrewarmEnd,
  LocalMpdServer
} from './DashMpdBuilder';
import {
  DOLBY_VISION_MODE_COMPAT,
  isDolbyVisionTrackPlayable,
  isTrackBaseLayerCompatibleDolbyVision
} from './DolbyVisionPolicy';
import { StaleCidRedirectCache } from './VideoCidRules';
import { shouldSkipSpeculativePreload } from './DashStreamCachePolicy';

export interface WarmVideoEntry {
  bvid: string;
  cid: number;
  qn: number;
  createdAt: number;
  confirmed: boolean;
  touchCancelled: boolean;
  streamFailed?: boolean;
  prewarmUrls: string[];
  detailTask: Promise<VideoDetailModel | null> | null;
  streamTask: Promise<PlayStreamBundle | null>;
  mp4Task: Promise<string> | null;
}

export interface WarmBangumiEntry {
  seasonId: number;
  epId: number;
  qn: number;
  createdAt: number;
  confirmed: boolean;
  touchCancelled: boolean;
  streamFailed?: boolean;
  prewarmUrls: string[];
  detailTask: Promise<VideoDetailModel | null>;
  streamTask: Promise<PlayStreamBundle | null>;
}

export interface WarmLiveEntry {
  roomId: number;
  qn: number;
  createdAt: number;
  failed: boolean;
  task: Promise<LivePlayInfo>;
}

interface WarmTrackPair {
  initial: VideoStreamTrack | null;
  upgradeTarget: VideoStreamTrack | null;
}

const CACHE_TTL_MS: number = 90000;
const LIVE_CACHE_TTL_MS: number = 12000;
const MAX_CACHE_SIZE: number = 8;
const MAX_BANGUMI_CACHE_SIZE: number = 4;
const MAX_LIVE_CACHE_SIZE: number = 4;

function matchesCodecPref(codecs: string, prefer: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  if (prefer === 'hevc') {
    return low.startsWith('hev') || low.startsWith('hvc') || low.startsWith('dvh1') || low.startsWith('dvhe');
  }
  if (prefer === 'av1') {
    return low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');
  }
  return low.startsWith('avc');
}

function isUhdTrackForWarm(t: VideoStreamTrack): boolean {
  return t.id >= 120 || t.width >= 2560 || t.height >= 1440;
}

function codecScoreForWarm(
  codecs: string,
  prefer: string,
  hdrCandidate: boolean,
  uhdCandidate: boolean = false
): number {
  const low: string = codecs.toLowerCase().trim();
  const isAvcLike: boolean = low.startsWith('avc');
  const isHevcLike: boolean = low.startsWith('hev') || low.startsWith('hvc') ||
    low.startsWith('dvh1') || low.startsWith('dvhe');
  const isAv1Like: boolean = low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');
  if (prefer === 'auto' || prefer === '') {
    if (hdrCandidate || uhdCandidate) {
      if (isHevcLike) {
        return 100;
      }
      if (isAvcLike) {
        return 75;
      }
      if (isAv1Like) {
        return 55;
      }
      return 30;
    }
    if (isAvcLike) {
      return 100;
    }
    if (isHevcLike) {
      return 85;
    }
    if (isAv1Like) {
      return 55;
    }
    return 30;
  }
  if (matchesCodecPref(codecs, prefer)) {
    return 100;
  }
  if (hdrCandidate) {
    if (isHevcLike) {
      return 85;
    }
    if (isAv1Like) {
      return 60;
    }
    return 40;
  }
  if (uhdCandidate) {
    if (isHevcLike) {
      return 85;
    }
    if (isAvcLike) {
      return 75;
    }
    if (isAv1Like) {
      return 55;
    }
    return 30;
  }
  if (isAvcLike) {
    return 80;
  }
  if (isHevcLike) {
    return 70;
  }
  if (isAv1Like) {
    return 50;
  }
  return 30;
}

function pickInitialAndTargetTracksForWarm(
  tracks: VideoStreamTrack[],
  targetQn: number,
  cfg: AppSettings,
  _allowFastStart: boolean
): WarmTrackPair {
  if (tracks.length === 0) {
    return { initial: null, upgradeTarget: null };
  }
  const isCell: boolean = NetUtil.isCellular();
  const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
  const hdrSupported: boolean = SafeArea.isDisplayHdrSupported();
  const dvMode: string = cfg.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
  let pool: VideoStreamTrack[] = tracks;
  let dvDowngraded: boolean = false;
  const playablePool: VideoStreamTrack[] = [];
  let filteredAnyDv: boolean = false;
  for (let i = 0; i < tracks.length; i++) {
    if (isDolbyVisionTrackPlayable(tracks[i], dvSupported, dvMode)) {
      playablePool.push(tracks[i]);
    } else {
      filteredAnyDv = true;
    }
  }
  if (filteredAnyDv && playablePool.length > 0) {
    pool = playablePool;
    if (isDolbyVisionQuality(targetQn)) {
      let stillHas126: boolean = false;
      for (let i = 0; i < playablePool.length; i++) {
        if (playablePool[i].id === 126) {
          stillHas126 = true;
          break;
        }
      }
      if (!stillHas126) {
        dvDowngraded = true;
      }
    }
  }
  let effectiveQn: number = targetQn;
  const allowAutoHdr: boolean = cfg.hdrPlayEnabled && hdrSupported &&
    !isCell && cfg.smoothPriority !== 'on';
  if (dvDowngraded) {
    // 杜比视界自动降级策略：屏幕支持 HDR 且开启 HDR 开关时优先预热 HDR 真彩 (125)，无 125 轨或不支持 HDR 时再降级 4K SDR (120)
    effectiveQn = (cfg.hdrPlayEnabled && hdrSupported) ? 125 : 120;
  } else if (allowAutoHdr && effectiveQn >= 120 && effectiveQn <= 125) {
    let has125: boolean = false;
    let hasCompat126: boolean = false;
    for (let i = 0; i < pool.length; i++) {
      if (pool[i].id === 125) {
        has125 = true;
        break;
      }
      if (pool[i].id === 126 && isTrackBaseLayerCompatibleDolbyVision(pool[i]) &&
        isDolbyVisionTrackPlayable(pool[i], dvSupported, dvMode)) {
        hasCompat126 = true;
      }
    }
    if (has125) {
      effectiveQn = 125;
    } else if (hasCompat126) {
      effectiveQn = 126;
    }
  }

  const avoidHdr: boolean = (dvDowngraded && (!cfg.hdrPlayEnabled || !hdrSupported)) ||
    (!cfg.hdrPlayEnabled && !isHdrQuality(effectiveQn));

  let target: VideoStreamTrack | null = null;
  let exactScore: number = -1;
  for (let i = 0; i < pool.length; i++) {
    const t: VideoStreamTrack = pool[i];
    if (t.id === effectiveQn && !(avoidHdr && isHdrTrack(t))) {
      const sc: number = codecScoreForWarm(t.codecs, cfg.preferVideoCodec, isHdrTrack(t), isUhdTrackForWarm(t));
      if (sc > exactScore) {
        exactScore = sc;
        target = t;
      }
    }
  }
  if (target === null && avoidHdr && effectiveQn >= 120) {
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id === 120 && !isDolbyVisionTrack(t)) {
        const sc: number = codecScoreForWarm(t.codecs, cfg.preferVideoCodec, false, true);
        if (sc > exactScore) {
          exactScore = sc;
          target = t;
        }
      }
    }
  }
  if (target === null) {
    let bestScore: number = -1;
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id > effectiveQn || (avoidHdr && isHdrTrack(t))) {
        continue;
      }
      const sc: number = codecScoreForWarm(t.codecs, cfg.preferVideoCodec, isHdrTrack(t), isUhdTrackForWarm(t));
      if (target === null || t.id > target.id || (t.id === target.id && sc > bestScore)) {
        target = t;
        bestScore = sc;
      }
    }
  }
  if (target === null) {
    target = pool[0];
    for (let i = 1; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      const tHdr: boolean = isHdrTrack(t);
      const fbHdr: boolean = isHdrTrack(target);
      if (avoidHdr && tHdr !== fbHdr) {
        if (!tHdr) {
          target = t;
        }
        continue;
      }
      if (t.id < target.id || (t.id === target.id &&
        codecScoreForWarm(t.codecs, cfg.preferVideoCodec, tHdr, isUhdTrackForWarm(t)) >
        codecScoreForWarm(target.codecs, cfg.preferVideoCodec, fbHdr, isUhdTrackForWarm(target)))) {
        target = t;
      }
    }
  }

  // 直接预热最终目标清晰度（与单轨目标 MPD 100% 对齐），彻底消除低清预热浪费与升清滞后模糊
  return { initial: target, upgradeTarget: null };
}

function pickAudioTrackForWarm(tracks: VideoStreamTrack[], targetQn: number): VideoStreamTrack | null {
  if (tracks.length === 0) {
    return null;
  }
  for (let i = 0; i < tracks.length; i++) {
    if (tracks[i].id === targetQn) {
      return tracks[i];
    }
  }
  let best: VideoStreamTrack = tracks[0];
  for (let i = 0; i < tracks.length; i++) {
    if (tracks[i].id <= targetQn && tracks[i].id > best.id) {
      best = tracks[i];
    }
  }
  return best;
}

function resolveDefaultQuality(cfg: AppSettings, qualityOverride?: number): number {
  const isCell: boolean = NetUtil.isCellular();
  let qn: number = qualityOverride !== undefined && qualityOverride > 0
    ? qualityOverride
    : (isCell ? cfg.cellularQuality : cfg.wifiQuality);
  if ((qualityOverride === undefined || qualityOverride <= 0) && !isCell &&
    cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() && qn === 120) {
    qn = 125;
  }
  return qn;
}

/**
 * 一触即缓 + 点击零等待积极预热引擎（对齐官方 B 站 / 抖音秒开链路）：
 * 1. 手指触及视频卡片瞬间（TouchType.Down，早于 onClick 100~160ms）即启动 playurl + RAM 积极缓存；
 *    若用户实际拖动列表滚动（位移 > 14vp），立即中止未固定的字节流零耗流，同时保留已取到的元数据；
 * 2. 确认点击瞬间固定缓存槽并并行拉满「首播视频轨 1.5~4MB + 音轨 256KB + 升清高画质轨 init+sidx 32KB」；
 * 3. 转场完毕 AVPlayer.prepare() 发起时，MPD + init + sidx + 完整首分片直接从本机 RAM 实时跟流秒开！
 */
export class PlayPreloadCache {
  private static entries: Map<string, WarmVideoEntry> = new Map<string, WarmVideoEntry>();
  private static order: string[] = [];
  private static bangumiEntries: Map<string, WarmBangumiEntry> = new Map<string, WarmBangumiEntry>();
  private static bangumiOrder: string[] = [];
  private static liveEntries: Map<string, WarmLiveEntry> = new Map<string, WarmLiveEntry>();
  private static liveOrder: string[] = [];
  private static readonly staleCidRedirects: StaleCidRedirectCache = new StaleCidRedirectCache();

  /** 解析已知换源失效旧 cid 的权威重定向（未记录时原样返回，不干扰多分 P 有效 cid） */
  static resolveKnownCid(bvid: string, cid: number): number {
    return PlayPreloadCache.staleCidRedirects.resolve(bvid, cid);
  }

  /** 记录已由 /x/web-interface/view 证实失效的 (bvid, staleCid) -> freshCid 映射并驱逐对应旧缓存槽 */
  static recordStaleCidRedirect(bvid: string, staleCid: number, freshCid: number): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '' || staleCid <= 0 || freshCid <= 0 || staleCid === freshCid) {
      return;
    }
    PlayPreloadCache.staleCidRedirects.record(cleanBv, staleCid, freshCid);
    const staleKey: string = PlayPreloadCache.makeKey(cleanBv, staleCid);
    PlayPreloadCache.entries.delete(staleKey);
    const oldIdx: number = PlayPreloadCache.order.indexOf(staleKey);
    if (oldIdx >= 0) {
      PlayPreloadCache.order.splice(oldIdx, 1);
    }
  }

  private static makeKey(bvid: string, cid: number): string {
    return cid > 0 ? (bvid + '_' + cid) : bvid;
  }

  private static makeBangumiKey(seasonId: number, epId: number): string {
    return epId > 0 ? ('ep_' + epId) : ('ss_' + seasonId);
  }

  private static shouldSkipSpeculativePrewarm(cfg: AppSettings): boolean {
    return shouldSkipSpeculativePreload({
      isCellular: NetUtil.isCellular(),
      dataSaverReadMode: cfg.dataSaverReadMode,
      cellularWarn: cfg.cellularWarn
    });
  }

  /** 解析实际生效的目标清晰度（override <= 0 时按当前网络自动跟随 Wi-Fi / 移动网络默认清晰度与 HDR 偏好） */
  static resolveDefaultQuality(qualityOverride?: number): number {
    return resolveDefaultQuality(PrefsStore.settings(), qualityOverride);
  }

  /** 对已拿到的 PlayStreamBundle 立即启动「首播轨 + 音轨 + 升清轨 sidx」并行流式 RAM 预缓存，返回预热主 URL 列表 */
  static prewarmBundle(
    bundle: PlayStreamBundle | null,
    targetQn: number,
    allowFastStart: boolean = true,
    pinned: boolean = true
  ): string[] {
    // 蜂窝下只共享播放地址和详情。由实际选中的播放会话请求首段，避免确认前回源及切条重复下载。
    if (bundle === null || bundle.dashVideos.length === 0 || NetUtil.isCellular()) {
      return [];
    }
    void LocalMpdServer.shared().warmUp();
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.playerEngine === 'direct_mp4') {
      return [];
    }
    let effQn: number = targetQn;
    if (cfg.smoothPriority === 'on' && effQn > 64) {
      effQn = 64;
    }
    const urls: string[] = [];
    const pair: WarmTrackPair = pickInitialAndTargetTracksForWarm(bundle.dashVideos, effQn, cfg, allowFastStart);
    if (pair.initial !== null) {
      const vTrack: VideoStreamTrack = pair.initial;
      const vOrdered: string[] = NetUtil.buildOrderedCdnUrls(
        vTrack.baseUrl,
        vTrack.backupUrls,
        cfg.cdnNode,
        cfg.biliDirectTraffic,
        cfg.customCdnHost
      );
      if (vOrdered.length > 0) {
        const prewarmEnd: number = (allowFastStart && cfg.smartFastStart)
          ? computeVideoPrewarmEnd(vTrack)
          : computeTrackSidxEnd(vTrack);
        LocalMpdServer.shared().prewarmTrackUrl(
          vOrdered[0],
          vTrack.mimeType !== '' ? vTrack.mimeType : 'video/mp4',
          prewarmEnd,
          vOrdered.slice(1),
          pinned
        );
        urls.push(vOrdered[0]);
      }
    }
    if (pair.upgradeTarget !== null) {
      const upTrack: VideoStreamTrack = pair.upgradeTarget;
      const uOrdered: string[] = NetUtil.buildOrderedCdnUrls(
        upTrack.baseUrl,
        upTrack.backupUrls,
        cfg.cdnNode,
        cfg.biliDirectTraffic,
        cfg.customCdnHost
      );
      if (uOrdered.length > 0) {
        LocalMpdServer.shared().prewarmTrackUrl(
          uOrdered[0],
          upTrack.mimeType !== '' ? upTrack.mimeType : 'video/mp4',
          computeTrackSidxEnd(upTrack),
          uOrdered.slice(1),
          pinned
        );
        urls.push(uOrdered[0]);
      }
    }
    const aQn: number = cfg.wifiAudioQuality;
    const aTrack: VideoStreamTrack | null = pickAudioTrackForWarm(bundle.dashAudios, aQn);
    if (aTrack !== null) {
      const aOrdered: string[] = cfg.audioIgnoreCdn
        ? [aTrack.baseUrl].concat(aTrack.backupUrls)
        : NetUtil.buildOrderedCdnUrls(
            aTrack.baseUrl,
            aTrack.backupUrls,
            cfg.cdnNode,
            cfg.biliDirectTraffic,
            cfg.customCdnHost
          );
      if (aOrdered.length > 0) {
        LocalMpdServer.shared().prewarmTrackUrl(
          aOrdered[0],
          aTrack.mimeType !== '' ? aTrack.mimeType : 'audio/mp4',
          allowFastStart ? computeAudioPrewarmEnd(aTrack) : computeTrackSidxEnd(aTrack),
          aOrdered.slice(1),
          pinned
        );
        urls.push(aOrdered[0]);
      }
    }
    return urls;
  }

  private static pinEntrySlots(entry: WarmVideoEntry): void {
    for (let i = 0; i < entry.prewarmUrls.length; i++) {
      LocalMpdServer.shared().pinSlotByUrl(entry.prewarmUrls[i]);
    }
  }

  private static evictVideoEntryIfSame(key: string, target: WarmVideoEntry): void {
    if (PlayPreloadCache.entries.get(key) === target) {
      PlayPreloadCache.entries.delete(key);
      const oldIdx: number = PlayPreloadCache.order.indexOf(key);
      if (oldIdx >= 0) {
        PlayPreloadCache.order.splice(oldIdx, 1);
      }
    }
  }

  private static evictBangumiEntryIfSame(key: string, target: WarmBangumiEntry): void {
    if (PlayPreloadCache.bangumiEntries.get(key) === target) {
      PlayPreloadCache.bangumiEntries.delete(key);
      const oldIdx: number = PlayPreloadCache.bangumiOrder.indexOf(key);
      if (oldIdx >= 0) {
        PlayPreloadCache.bangumiOrder.splice(oldIdx, 1);
      }
    }
  }

  /** 主动清除指定视频的预热缓存槽（手动点击「重试播放」时避免复用历史失败或过期预热任务） */
  static invalidateVideo(bvid: string, cid: number = 0): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return;
    }
    const keysToDrop: string[] = [cleanBv];
    if (cid > 0) {
      keysToDrop.push(PlayPreloadCache.makeKey(cleanBv, cid));
    }
    const effectiveCid: number = PlayPreloadCache.resolveKnownCid(cleanBv, cid);
    if (effectiveCid > 0 && effectiveCid !== cid) {
      keysToDrop.push(PlayPreloadCache.makeKey(cleanBv, effectiveCid));
    }
    const prefix: string = cleanBv + '_';
    PlayPreloadCache.entries.forEach((_v: WarmVideoEntry, k: string) => {
      if (k.startsWith(prefix) && keysToDrop.indexOf(k) < 0) {
        keysToDrop.push(k);
      }
    });
    for (let i = 0; i < keysToDrop.length; i++) {
      const k: string = keysToDrop[i];
      const hit: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(k);
      if (hit !== undefined && !hit.confirmed) {
        PlayPreloadCache.abortUnconfirmedVideoEntry(hit);
      }
      PlayPreloadCache.entries.delete(k);
      const oldIdx: number = PlayPreloadCache.order.indexOf(k);
      if (oldIdx >= 0) {
        PlayPreloadCache.order.splice(oldIdx, 1);
      }
    }
  }

  /** 主动清除指定番剧/影视剧集的预热缓存槽（手动点击「重试播放」时避免复用历史失败或过期预热任务） */
  static invalidateBangumi(seasonId: number, epId: number): void {
    if (seasonId <= 0 && epId <= 0) {
      return;
    }
    const keysToDrop: string[] = [];
    if (epId > 0) {
      keysToDrop.push(PlayPreloadCache.makeBangumiKey(seasonId, epId));
    }
    if (seasonId > 0) {
      const ssKey: string = PlayPreloadCache.makeBangumiKey(seasonId, 0);
      if (keysToDrop.indexOf(ssKey) < 0) {
        keysToDrop.push(ssKey);
      }
    }
    PlayPreloadCache.bangumiEntries.forEach((v: WarmBangumiEntry, k: string) => {
      const matchEp: boolean = epId > 0 && v.epId === epId;
      const matchSeasonOnly: boolean = epId <= 0 && seasonId > 0 && v.seasonId === seasonId;
      if ((matchEp || matchSeasonOnly) && keysToDrop.indexOf(k) < 0) {
        keysToDrop.push(k);
      }
    });
    for (let i = 0; i < keysToDrop.length; i++) {
      const k: string = keysToDrop[i];
      const hit: WarmBangumiEntry | undefined = PlayPreloadCache.bangumiEntries.get(k);
      if (hit !== undefined && !hit.confirmed) {
        PlayPreloadCache.abortUnconfirmedBangumiEntry(hit);
      }
      PlayPreloadCache.bangumiEntries.delete(k);
      const oldIdx: number = PlayPreloadCache.bangumiOrder.indexOf(k);
      if (oldIdx >= 0) {
        PlayPreloadCache.bangumiOrder.splice(oldIdx, 1);
      }
    }
  }

  private static storeVideoEntry(key: string, entry: WarmVideoEntry): void {
    PlayPreloadCache.entries.set(key, entry);
    const oldIdx: number = PlayPreloadCache.order.indexOf(key);
    if (oldIdx >= 0) {
      PlayPreloadCache.order.splice(oldIdx, 1);
    }
    PlayPreloadCache.order.push(key);
    while (PlayPreloadCache.order.length > MAX_CACHE_SIZE) {
      const oldKey: string | undefined = PlayPreloadCache.order.shift();
      if (oldKey !== undefined && oldKey !== key) {
        PlayPreloadCache.entries.delete(oldKey);
      }
    }
  }

  /**
   * 手指刚触及视频卡片（TouchType.Down）时立即起飞预缓存，抢跑 onClick 100~160ms：
   * - cid 已知时仅发 playurl + 积极 RAM 预拉取（不发重型 detail 节省滚动开销）；
   * - 若后续变成滑动而非点击，由 cancelTouchPrewarm 立即中止字节流。
   */
  static warmOnTouch(bvid: string, cid: number, qualityOverride?: number): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return;
    }
    const effectiveCid: number = PlayPreloadCache.resolveKnownCid(cleanBv, cid);
    const cfg: AppSettings = PrefsStore.settings();
    if (PlayPreloadCache.shouldSkipSpeculativePrewarm(cfg)) {
      return;
    }
    void LocalMpdServer.shared().warmUp();
    if (shouldWarmAvPlayerDuringTouchPrewarm(true)) {
      AvPlayerController.warmPool();
    }
    const qn: number = resolveDefaultQuality(cfg, qualityOverride);
    const allowFast: boolean = qualityOverride === undefined || qualityOverride > 32;
    const key: string = PlayPreloadCache.makeKey(cleanBv, effectiveCid);
    const now: number = Date.now();
    const existing: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(key) ??
      (effectiveCid > 0 ? PlayPreloadCache.entries.get(cleanBv) : undefined);
    if (existing !== undefined && (now - existing.createdAt) < CACHE_TTL_MS && existing.streamFailed !== true) {
      existing.touchCancelled = false;
      if (existing.prewarmUrls.length === 0) {
        void existing.streamTask.then((bundle: PlayStreamBundle | null) => {
          if (bundle !== null && !existing.touchCancelled && existing.prewarmUrls.length === 0) {
            existing.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, existing.qn, allowFast, existing.confirmed);
          }
        });
      }
      return;
    }

    const entry: WarmVideoEntry = {
      bvid: cleanBv,
      cid: effectiveCid,
      qn: qn,
      createdAt: now,
      confirmed: false,
      touchCancelled: false,
      streamFailed: false,
      prewarmUrls: [],
      detailTask: null,
      streamTask: Promise.resolve(null),
      mp4Task: null
    };

    if (effectiveCid > 0) {
      entry.streamTask = BiliVideoApi.fetchPlayUrl(cleanBv, effectiveCid, qn).then((bundle: PlayStreamBundle | null) => {
        if (bundle !== null && !entry.touchCancelled) {
          entry.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, qn, allowFast, entry.confirmed);
        } else if (bundle === null) {
          entry.streamFailed = true;
          PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        }
        return bundle;
      }).catch(() => {
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      });
      if (cfg.playerEngine === 'direct_mp4') {
        entry.mp4Task = BiliVideoApi.fetchDirectMp4Url(cleanBv, effectiveCid, Math.min(qn, 64));
      }
    } else {
      entry.detailTask = BiliVideoApi.fetchDetail(cleanBv);
      entry.streamTask = entry.detailTask.then((d: VideoDetailModel | null) => {
        if (entry.touchCancelled) {
          entry.streamFailed = true;
          PlayPreloadCache.evictVideoEntryIfSame(key, entry);
          return null;
        }
        if (d !== null && d.cid > 0) {
          entry.cid = d.cid;
          return BiliVideoApi.fetchPlayUrl(cleanBv, d.cid, qn).then((bundle: PlayStreamBundle | null) => {
            if (bundle !== null && !entry.touchCancelled) {
              entry.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, qn, allowFast, entry.confirmed);
            } else if (bundle === null) {
              entry.streamFailed = true;
              PlayPreloadCache.evictVideoEntryIfSame(key, entry);
            }
            return bundle;
          }).catch(() => {
            entry.streamFailed = true;
            PlayPreloadCache.evictVideoEntryIfSame(key, entry);
            return null;
          });
        }
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      }).catch(() => {
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      });
      if (cfg.playerEngine === 'direct_mp4') {
        entry.mp4Task = entry.detailTask.then((d: VideoDetailModel | null) => {
          if (entry.touchCancelled) {
            return '';
          }
          if (d !== null && d.cid > 0) {
            return BiliVideoApi.fetchDirectMp4Url(cleanBv, d.cid, Math.min(qn, 64));
          }
          return '';
        });
      }
    }
    PlayPreloadCache.storeVideoEntry(key, entry);
  }

  private static abortUnconfirmedVideoEntry(entry: WarmVideoEntry): void {
    entry.touchCancelled = true;
    const urls: string[] = entry.prewarmUrls;
    entry.prewarmUrls = [];
    for (let i = 0; i < urls.length; i++) {
      LocalMpdServer.shared().cancelUnpinnedSlot(urls[i]);
    }
  }

  private static abortUnconfirmedBangumiEntry(entry: WarmBangumiEntry): void {
    entry.touchCancelled = true;
    const urls: string[] = entry.prewarmUrls;
    entry.prewarmUrls = [];
    for (let i = 0; i < urls.length; i++) {
      LocalMpdServer.shared().cancelUnpinnedSlot(urls[i]);
    }
  }

  /** 用户手指按下后发生列表滑动（非点击）时，中止未确认的触屏字节下载，避免滚动浪费流量 */
  static cancelTouchPrewarm(bvid: string, cid: number): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return;
    }
    const effectiveCid: number = PlayPreloadCache.resolveKnownCid(cleanBv, cid);
    const key: string = PlayPreloadCache.makeKey(cleanBv, effectiveCid);
    const directHit: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(key);
    const hitKey: string = directHit !== undefined ? key : cleanBv;
    const entry: WarmVideoEntry | undefined = directHit ??
      (effectiveCid > 0 ? PlayPreloadCache.entries.get(cleanBv) : undefined);
    if (entry === undefined || entry.confirmed) {
      return;
    }
    PlayPreloadCache.abortUnconfirmedVideoEntry(entry);
    PlayPreloadCache.entries.delete(hitKey);
    const oIdx: number = PlayPreloadCache.order.indexOf(hitKey);
    if (oIdx >= 0) {
      PlayPreloadCache.order.splice(oIdx, 1);
    }
  }

  /** 横向切页手势接管瞬间统一中止全部未确认触屏预热（防视频/番剧大字节 206 预拉取抢占网络池与主线程） */
  static cancelAllUnconfirmedTouchPrewarms(): void {
    const videoDropKeys: string[] = [];
    PlayPreloadCache.entries.forEach((entry: WarmVideoEntry, k: string) => {
      if (!entry.confirmed) {
        PlayPreloadCache.abortUnconfirmedVideoEntry(entry);
        videoDropKeys.push(k);
      }
    });
    for (let i = 0; i < videoDropKeys.length; i++) {
      const k: string = videoDropKeys[i];
      PlayPreloadCache.entries.delete(k);
      const oIdx: number = PlayPreloadCache.order.indexOf(k);
      if (oIdx >= 0) {
        PlayPreloadCache.order.splice(oIdx, 1);
      }
    }
    const bgmDropKeys: string[] = [];
    PlayPreloadCache.bangumiEntries.forEach((entry: WarmBangumiEntry, k: string) => {
      if (!entry.confirmed) {
        PlayPreloadCache.abortUnconfirmedBangumiEntry(entry);
        bgmDropKeys.push(k);
      }
    });
    for (let i = 0; i < bgmDropKeys.length; i++) {
      const k: string = bgmDropKeys[i];
      PlayPreloadCache.bangumiEntries.delete(k);
      const oIdx: number = PlayPreloadCache.bangumiOrder.indexOf(k);
      if (oIdx >= 0) {
        PlayPreloadCache.bangumiOrder.splice(oIdx, 1);
      }
    }
  }

  /** 在卡片确认点击或 Story 下一条预取时调用，立即晋升并全速并发预热详情 + 播放流 + 完整首分片 */
  static warmVideo(
    bvid: string,
    cid: number,
    qualityOverride?: number,
    includeDetail: boolean = true,
    pinned: boolean = true,
    scope: 'media' | 'address' = 'media',
    canPrewarmMedia?: () => boolean
  ): WarmVideoEntry | null {
    const addressOnly: boolean = scope === 'address';
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return null;
    }
    const effectiveCid: number = PlayPreloadCache.resolveKnownCid(cleanBv, cid);
    const cfg: AppSettings = PrefsStore.settings();
    const qn: number = resolveDefaultQuality(cfg, qualityOverride);
    const allowFast: boolean = qn > 32;
    const key: string = PlayPreloadCache.makeKey(cleanBv, effectiveCid);
    const now: number = Date.now();
    const existing: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(key) ??
      (effectiveCid > 0 ? PlayPreloadCache.entries.get(cleanBv) : undefined);

    if (!addressOnly) {
      void LocalMpdServer.shared().warmUp();
      AvPlayerController.warmPool();
    }

    if (existing !== undefined && (now - existing.createdAt) < CACHE_TTL_MS && existing.streamFailed !== true) {
      existing.touchCancelled = false;
      if (pinned) {
        existing.confirmed = true;
        PlayPreloadCache.pinEntrySlots(existing);
      }
      if (includeDetail && existing.detailTask === null) {
        existing.detailTask = BiliVideoApi.fetchDetail(cleanBv);
      }
      if (!addressOnly && existing.prewarmUrls.length === 0) {
        void existing.streamTask.then((bundle: PlayStreamBundle | null) => {
          if (bundle !== null && !existing.touchCancelled && existing.prewarmUrls.length === 0 &&
            (canPrewarmMedia === undefined || canPrewarmMedia())) {
            existing.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, existing.qn, allowFast, existing.confirmed);
          }
        });
      }
      return existing;
    }

    const entry: WarmVideoEntry = {
      bvid: cleanBv,
      cid: effectiveCid,
      qn: qn,
      createdAt: now,
      confirmed: pinned,
      touchCancelled: false,
      streamFailed: false,
      prewarmUrls: [],
      detailTask: includeDetail ? BiliVideoApi.fetchDetail(cleanBv) : null,
      streamTask: Promise.resolve(null),
      mp4Task: null
    };

    if (effectiveCid > 0) {
      entry.streamTask = BiliVideoApi.fetchPlayUrl(cleanBv, effectiveCid, qn).then((bundle: PlayStreamBundle | null) => {
        if (!addressOnly && bundle !== null && !entry.touchCancelled &&
          (canPrewarmMedia === undefined || canPrewarmMedia())) {
          entry.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, qn, allowFast, entry.confirmed);
        } else if (bundle === null) {
          entry.streamFailed = true;
          PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        }
        return bundle;
      }).catch(() => {
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      });
      if (cfg.playerEngine === 'direct_mp4') {
        entry.mp4Task = BiliVideoApi.fetchDirectMp4Url(cleanBv, effectiveCid, Math.min(qn, 64));
      }
    } else {
      if (entry.detailTask === null) {
        entry.detailTask = BiliVideoApi.fetchDetail(cleanBv);
      }
      entry.streamTask = entry.detailTask.then((d: VideoDetailModel | null) => {
        if (d !== null && d.cid > 0) {
          entry.cid = d.cid;
          return BiliVideoApi.fetchPlayUrl(cleanBv, d.cid, qn).then((bundle: PlayStreamBundle | null) => {
            if (!addressOnly && bundle !== null && !entry.touchCancelled &&
              (canPrewarmMedia === undefined || canPrewarmMedia())) {
              entry.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, qn, allowFast, entry.confirmed);
            } else if (bundle === null) {
              entry.streamFailed = true;
              PlayPreloadCache.evictVideoEntryIfSame(key, entry);
            }
            return bundle;
          }).catch(() => {
            entry.streamFailed = true;
            PlayPreloadCache.evictVideoEntryIfSame(key, entry);
            return null;
          });
        }
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      }).catch(() => {
        entry.streamFailed = true;
        PlayPreloadCache.evictVideoEntryIfSame(key, entry);
        return null;
      });
      if (cfg.playerEngine === 'direct_mp4') {
        entry.mp4Task = entry.detailTask.then((d: VideoDetailModel | null) => {
          if (entry.touchCancelled) {
            return '';
          }
          if (d !== null && d.cid > 0) {
            return BiliVideoApi.fetchDirectMp4Url(cleanBv, d.cid, Math.min(qn, 64));
          }
          return '';
        });
      }
    }

    PlayPreloadCache.storeVideoEntry(key, entry);
    return entry;
  }

  /** Wi-Fi 下当前视频首帧稳定后，在后台静默预缓存下一分 P / 下一连播视频（不固定槽位，随 LRU 弹性回收） */
  static warmNextInBackground(bvid: string, cid: number): void {
    if (NetUtil.isCellular() || bvid.trim() === '') {
      return;
    }
    PlayPreloadCache.warmVideo(bvid, cid, undefined, false, false);
  }

  /** 番剧卡片按下/点击瞬间并发预拉取番剧详情 + 剧集播放流 + 首分片 RAM 缓存 */
  static warmBangumi(seasonId: number, epId: number, fromTouch: boolean = false): WarmBangumiEntry | null {
    if (seasonId <= 0 && epId <= 0) {
      return null;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (fromTouch && PlayPreloadCache.shouldSkipSpeculativePrewarm(cfg)) {
      return null;
    }
    void LocalMpdServer.shared().warmUp();
    if (shouldWarmAvPlayerDuringTouchPrewarm(fromTouch)) {
      AvPlayerController.warmPool();
    }
    const qn: number = resolveDefaultQuality(cfg);
    const key: string = PlayPreloadCache.makeBangumiKey(seasonId, epId);
    const now: number = Date.now();
    const existing: WarmBangumiEntry | undefined = PlayPreloadCache.bangumiEntries.get(key);
    if (existing !== undefined && (now - existing.createdAt) < CACHE_TTL_MS && existing.streamFailed !== true) {
      existing.touchCancelled = false;
      if (!fromTouch) {
        existing.confirmed = true;
        for (let i = 0; i < existing.prewarmUrls.length; i++) {
          LocalMpdServer.shared().pinSlotByUrl(existing.prewarmUrls[i]);
        }
      }
      if (existing.prewarmUrls.length === 0) {
        void existing.streamTask.then((bundle: PlayStreamBundle | null) => {
          if (bundle !== null && !existing.touchCancelled && existing.prewarmUrls.length === 0) {
            existing.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, existing.qn, true, existing.confirmed);
          }
        });
      }
      return existing;
    }

    const detailTask: Promise<VideoDetailModel | null> = BiliVideoApi.fetchBangumiDetail(seasonId, epId);
    const entry: WarmBangumiEntry = {
      seasonId: seasonId,
      epId: epId,
      qn: qn,
      createdAt: now,
      confirmed: !fromTouch,
      touchCancelled: false,
      streamFailed: false,
      prewarmUrls: [],
      detailTask: detailTask,
      streamTask: Promise.resolve(null)
    };
    entry.streamTask = detailTask.then((d: VideoDetailModel | null) => {
      if (d === null || entry.touchCancelled) {
        entry.streamFailed = true;
        PlayPreloadCache.evictBangumiEntryIfSame(key, entry);
        return null;
      }
      let activeEpId: number = epId;
      if (activeEpId <= 0 && d.seasonEpisodes !== undefined && d.seasonEpisodes.length > 0) {
        activeEpId = d.seasonEpisodes[0].epId ?? 0;
      }
      entry.epId = activeEpId;
      return BiliVideoApi.fetchBangumiPlayUrl(activeEpId, d.cid, qn).then((bundle: PlayStreamBundle | null) => {
        if (bundle !== null && !entry.touchCancelled) {
          entry.prewarmUrls = PlayPreloadCache.prewarmBundle(bundle, qn, true, entry.confirmed);
        } else if (bundle === null) {
          entry.streamFailed = true;
          PlayPreloadCache.evictBangumiEntryIfSame(key, entry);
        }
        return bundle;
      }).catch(() => {
        entry.streamFailed = true;
        PlayPreloadCache.evictBangumiEntryIfSame(key, entry);
        return null;
      });
    }).catch(() => {
      entry.streamFailed = true;
      PlayPreloadCache.evictBangumiEntryIfSame(key, entry);
      return null;
    });

    PlayPreloadCache.bangumiEntries.set(key, entry);
    const oldIdx: number = PlayPreloadCache.bangumiOrder.indexOf(key);
    if (oldIdx >= 0) {
      PlayPreloadCache.bangumiOrder.splice(oldIdx, 1);
    }
    PlayPreloadCache.bangumiOrder.push(key);
    while (PlayPreloadCache.bangumiOrder.length > MAX_BANGUMI_CACHE_SIZE) {
      const oldKey: string | undefined = PlayPreloadCache.bangumiOrder.shift();
      if (oldKey !== undefined && oldKey !== key) {
        PlayPreloadCache.bangumiEntries.delete(oldKey);
      }
    }
    return entry;
  }

  static cancelTouchBangumi(seasonId: number, epId: number): void {
    const key: string = PlayPreloadCache.makeBangumiKey(seasonId, epId);
    const entry: WarmBangumiEntry | undefined = PlayPreloadCache.bangumiEntries.get(key);
    if (entry === undefined || entry.confirmed) {
      return;
    }
    PlayPreloadCache.abortUnconfirmedBangumiEntry(entry);
    PlayPreloadCache.bangumiEntries.delete(key);
    const oIdx: number = PlayPreloadCache.bangumiOrder.indexOf(key);
    if (oIdx >= 0) {
      PlayPreloadCache.bangumiOrder.splice(oIdx, 1);
    }
  }

  static takeBangumi(seasonId: number, epId: number): WarmBangumiEntry | null {
    const now: number = Date.now();
    const key: string = PlayPreloadCache.makeBangumiKey(seasonId, epId);
    let hit: WarmBangumiEntry | undefined = PlayPreloadCache.bangumiEntries.get(key);
    let hitKey: string = key;
    if (hit === undefined && epId > 0 && seasonId > 0) {
      hitKey = PlayPreloadCache.makeBangumiKey(seasonId, 0);
      hit = PlayPreloadCache.bangumiEntries.get(hitKey);
    }
    if (hit === undefined) {
      return null;
    }
    PlayPreloadCache.bangumiEntries.delete(hitKey);
    if ((now - hit.createdAt) > CACHE_TTL_MS || hit.streamFailed === true) {
      return null;
    }
    hit.confirmed = true;
    hit.touchCancelled = false;
    for (let i = 0; i < hit.prewarmUrls.length; i++) {
      LocalMpdServer.shared().pinSlotByUrl(hit.prewarmUrls[i]);
    }
    return hit;
  }

  /** 将已拉取完成的 detail + stream 直接移交下一页面（如 PlayerPage 自动跳转 StoryPage 零重复请求） */
  static putReady(
    bvid: string,
    cid: number,
    qn: number,
    detail: VideoDetailModel | null,
    stream: PlayStreamBundle,
    pendingDetailTask: Promise<VideoDetailModel | null> | null = null
  ): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return;
    }
    const key: string = PlayPreloadCache.makeKey(cleanBv, cid);
    const urls: string[] = PlayPreloadCache.prewarmBundle(stream, qn, qn > 32, true);
    const entry: WarmVideoEntry = {
      bvid: cleanBv,
      cid: cid,
      qn: qn,
      createdAt: Date.now(),
      confirmed: true,
      touchCancelled: false,
      prewarmUrls: urls,
      detailTask: detail !== null ? Promise.resolve(detail) : pendingDetailTask,
      streamTask: Promise.resolve(stream),
      mp4Task: null
    };
    PlayPreloadCache.storeVideoEntry(key, entry);
  }

  /** 取出并消费匹配该视频的预热任务（支持精确 bvid+cid 或仅 bvid 匹配） */
  static take(bvid: string, cid: number): WarmVideoEntry | null {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return null;
    }
    const effectiveCid: number = PlayPreloadCache.resolveKnownCid(cleanBv, cid);
    const now: number = Date.now();
    const exactKey: string = PlayPreloadCache.makeKey(cleanBv, effectiveCid);
    let hit: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(exactKey);
    let hitKey: string = exactKey;
    if (hit === undefined && effectiveCid > 0) {
      hit = PlayPreloadCache.entries.get(cleanBv);
      hitKey = cleanBv;
    }
    if (hit === undefined && effectiveCid <= 0) {
      // 兼容仅传 bvid 取回按 bvid_cid 缓存的条目
      const prefix: string = cleanBv + '_';
      PlayPreloadCache.entries.forEach((v: WarmVideoEntry, k: string) => {
        if (hit === undefined && k.startsWith(prefix)) {
          hit = v;
          hitKey = k;
        }
      });
    }
    if (hit === undefined) {
      return null;
    }
    PlayPreloadCache.entries.delete(hitKey);
    if ((now - hit.createdAt) > CACHE_TTL_MS || hit.streamFailed === true) {
      return null;
    }
    hit.confirmed = true;
    hit.touchCancelled = false;
    PlayPreloadCache.pinEntrySlots(hit);
    return hit;
  }

  private static makeLiveKey(roomId: number, qn: number): string {
    return String(Math.floor(roomId)) + '_' + String(Math.floor(qn));
  }

  /** 进入直播间路由瞬间并发预拉直播流地址并预热空闲 AVPlayer，与入场推页动画并行缩短首帧耗时 */
  static warmLive(roomId: number, qualityOverride?: number): void {
    const rid: number = Math.floor(roomId);
    if (rid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.liveAutoPlayOnEnter) {
      return;
    }
    const qn: number = qualityOverride !== undefined && qualityOverride > 0
      ? Math.floor(qualityOverride)
      : (cfg.liveQuality > 0 ? Math.floor(cfg.liveQuality) : 150);
    AvPlayerController.warmPool();
    const key: string = PlayPreloadCache.makeLiveKey(rid, qn);
    const now: number = Date.now();
    const existing: WarmLiveEntry | undefined = PlayPreloadCache.liveEntries.get(key);
    if (existing !== undefined && !existing.failed && (now - existing.createdAt) <= LIVE_CACHE_TTL_MS) {
      return;
    }
    const emptyLive: LivePlayInfo = {
      roomId: rid,
      liveStatus: 0,
      currentQn: qn,
      qualities: [],
      candidates: [],
      errorMsg: ''
    };
    const entry: WarmLiveEntry = {
      roomId: rid,
      qn: qn,
      createdAt: now,
      failed: false,
      task: Promise.resolve(emptyLive)
    };
    entry.task = BiliLiveApi.fetchLivePlayInfo(rid, qn).then((info: LivePlayInfo): LivePlayInfo => {
      if (info.candidates.length === 0) {
        entry.failed = true;
      }
      return info;
    }).catch((): LivePlayInfo => {
      entry.failed = true;
      return emptyLive;
    });
    PlayPreloadCache.liveEntries.set(key, entry);
    const oldIdx: number = PlayPreloadCache.liveOrder.indexOf(key);
    if (oldIdx >= 0) {
      PlayPreloadCache.liveOrder.splice(oldIdx, 1);
    }
    PlayPreloadCache.liveOrder.push(key);
    while (PlayPreloadCache.liveOrder.length > MAX_LIVE_CACHE_SIZE) {
      const oldKey: string | undefined = PlayPreloadCache.liveOrder.shift();
      if (oldKey !== undefined && oldKey !== key) {
        PlayPreloadCache.liveEntries.delete(oldKey);
      }
    }
  }

  /** 消费匹配房号与画质的在途直播流预拉任务（过期或失败自动忽略，退回实时拉取） */
  static takeLive(roomId: number, qn: number): Promise<LivePlayInfo> | null {
    const rid: number = Math.floor(roomId);
    const targetQn: number = Math.floor(qn);
    if (rid <= 0 || targetQn <= 0) {
      return null;
    }
    const key: string = PlayPreloadCache.makeLiveKey(rid, targetQn);
    const hit: WarmLiveEntry | undefined = PlayPreloadCache.liveEntries.get(key);
    if (hit === undefined) {
      return null;
    }
    PlayPreloadCache.liveEntries.delete(key);
    const idx: number = PlayPreloadCache.liveOrder.indexOf(key);
    if (idx >= 0) {
      PlayPreloadCache.liveOrder.splice(idx, 1);
    }
    if (hit.failed || (Date.now() - hit.createdAt) > LIVE_CACHE_TTL_MS) {
      return null;
    }
    return hit.task;
  }
}
