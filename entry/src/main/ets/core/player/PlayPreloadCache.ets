import { SafeArea } from '../../common/SafeArea';
import { PlayStreamBundle, VideoDetailModel, VideoStreamTrack } from '../../common/Types';
import { BiliVideoApi, isHdrQuality, isHdrTrack } from '../api/BiliVideoApi';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { computeAudioPrewarmEnd, computeVideoPrewarmEnd, LocalMpdServer } from './DashMpdBuilder';

export interface WarmVideoEntry {
  bvid: string;
  cid: number;
  qn: number;
  createdAt: number;
  detailTask: Promise<VideoDetailModel | null> | null;
  streamTask: Promise<PlayStreamBundle | null>;
  mp4Task: Promise<string> | null;
}

const CACHE_TTL_MS: number = 90000;
const MAX_CACHE_SIZE: number = 6;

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

function codecScoreForWarm(codecs: string, prefer: string, hdrCandidate: boolean): number {
  if (matchesCodecPref(codecs, prefer)) {
    return 100;
  }
  const low: string = codecs.toLowerCase().trim();
  const isHevcLike: boolean = low.startsWith('hev') || low.startsWith('hvc') ||
    low.startsWith('dvh1') || low.startsWith('dvhe');
  const isAv1Like: boolean = low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');
  if (hdrCandidate) {
    if (isHevcLike) {
      return 85;
    }
    if (isAv1Like) {
      return 60;
    }
    return 40;
  }
  if (low.startsWith('avc')) {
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

function codecFamilyForWarm(codecs: string): string {
  const low: string = codecs.toLowerCase().trim();
  if (low.startsWith('dvh1') || low.startsWith('dvhe') || low.startsWith('dav1')) {
    return 'dv';
  }
  if (low.startsWith('hev1.2.') || low.startsWith('hvc1.2.')) {
    return 'hevc10';
  }
  if (low.startsWith('hev') || low.startsWith('hvc')) {
    return 'hevc';
  }
  if (low.startsWith('av01.')) {
    const parts: string[] = low.split('.');
    if (parts.length >= 4 && (parts[3] === '10' || parts[3] === '12')) {
      return 'av1_10';
    }
    return 'av1';
  }
  if (low.startsWith('av1')) {
    return 'av1';
  }
  return 'avc';
}

function pickInitialTrackForWarm(
  tracks: VideoStreamTrack[],
  targetQn: number,
  cfg: AppSettings,
  allowFastStart: boolean
): VideoStreamTrack | null {
  if (tracks.length === 0) {
    return null;
  }
  const isCell: boolean = NetUtil.isCellular();
  let effectiveQn: number = targetQn;
  const allowAutoHdr: boolean = cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() &&
    !isCell && cfg.smoothPriority !== 'on';
  if (allowAutoHdr && effectiveQn >= 120 && effectiveQn < 125) {
    for (let i = 0; i < tracks.length; i++) {
      if (tracks[i].id === 125) {
        effectiveQn = 125;
        break;
      }
    }
  }

  let target: VideoStreamTrack | null = null;
  let exactScore: number = -1;
  for (let i = 0; i < tracks.length; i++) {
    const t: VideoStreamTrack = tracks[i];
    if (t.id === effectiveQn) {
      const sc: number = codecScoreForWarm(t.codecs, cfg.preferVideoCodec, isHdrTrack(t));
      if (sc > exactScore) {
        exactScore = sc;
        target = t;
      }
    }
  }
  if (target === null) {
    const avoidHdr: boolean = !cfg.hdrPlayEnabled && !isHdrQuality(effectiveQn);
    let bestScore: number = -1;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id > effectiveQn || (avoidHdr && isHdrTrack(t))) {
        continue;
      }
      const sc: number = codecScoreForWarm(t.codecs, cfg.preferVideoCodec, isHdrTrack(t));
      if (target === null || t.id > target.id || (t.id === target.id && sc > bestScore)) {
        target = t;
        bestScore = sc;
      }
    }
  }
  if (target === null) {
    target = tracks[0];
    for (let i = 1; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id < target.id || (t.id === target.id &&
        codecScoreForWarm(t.codecs, cfg.preferVideoCodec, isHdrTrack(t)) >
        codecScoreForWarm(target.codecs, cfg.preferVideoCodec, isHdrTrack(target)))) {
        target = t;
      }
    }
  }

  if (allowFastStart && cfg.smartFastStart && target.id > 32 && !isHdrTrack(target)) {
    const targetFam: string = codecFamilyForWarm(target.codecs);
    let q480: VideoStreamTrack | null = null;
    let q360: VideoStreamTrack | null = null;
    let lowestBelow: VideoStreamTrack | null = null;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id >= target.id || isHdrTrack(t) || codecFamilyForWarm(t.codecs) !== targetFam) {
        continue;
      }
      if (lowestBelow === null || t.id < lowestBelow.id) {
        lowestBelow = t;
      }
      if (t.id === 32 && (q480 === null || t.bandwidth < q480.bandwidth)) {
        q480 = t;
      } else if (t.id === 16 && (q360 === null || t.bandwidth < q360.bandwidth)) {
        q360 = t;
      }
    }
    if (isCell) {
      if (q360 !== null) {
        return q360;
      }
      if (q480 !== null) {
        return q480;
      }
    } else {
      if (q480 !== null) {
        return q480;
      }
      if (q360 !== null) {
        return q360;
      }
    }
    if (lowestBelow !== null) {
      return lowestBelow;
    }
  }
  return target;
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

/**
 * 点击瞬间零等待预热引擎（对齐官方 B 站 / 抖音秒开链路）：
 * 1. 用户点击视频卡片瞬间（路由转场动画开始前）即并发发出 detail + playurl；
 * 2. playurl 返回瞬间立即经由 rcp HTTP/2 热连接池并行流式预拉取「视频首段 256~512KB + 音频首段 64KB」到本机 RAM；
 * 3. 转场完毕 AVPlayer.prepare() 发起时，MPD + 视频/音频 init + sidx + 首分片全部 < 1ms 从本机 RAM 命中并支持前缀无缝拼接！
 */
export class PlayPreloadCache {
  private static entries: Map<string, WarmVideoEntry> = new Map<string, WarmVideoEntry>();
  private static order: string[] = [];

  private static makeKey(bvid: string, cid: number): string {
    return cid > 0 ? (bvid + '_' + cid) : bvid;
  }

  /** 对已拿到的 PlayStreamBundle 立即启动视频首段 + 音频首段流式 RAM 预热（与 AvPlayerController 选轨逻辑严格对齐） */
  static prewarmBundle(bundle: PlayStreamBundle | null, targetQn: number, allowFastStart: boolean = true): void {
    void LocalMpdServer.shared().warmUp();
    if (bundle === null || bundle.dashVideos.length === 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.playerEngine === 'direct_mp4') {
      return;
    }
    let effQn: number = targetQn;
    if (cfg.smoothPriority === 'on' && effQn > 64) {
      effQn = 64;
    }
    const vTrack: VideoStreamTrack | null = pickInitialTrackForWarm(bundle.dashVideos, effQn, cfg, allowFastStart);
    if (vTrack !== null) {
      const vOrdered: string[] = NetUtil.buildOrderedCdnUrls(
        vTrack.baseUrl,
        vTrack.backupUrls,
        cfg.cdnNode,
        cfg.biliDirectTraffic,
        cfg.customCdnHost
      );
      if (vOrdered.length > 0) {
        LocalMpdServer.shared().prewarmTrackUrl(
          vOrdered[0],
          vTrack.mimeType !== '' ? vTrack.mimeType : 'video/mp4',
          computeVideoPrewarmEnd(vTrack),
          vOrdered.slice(1)
        );
      }
    }
    const aQn: number = NetUtil.isCellular() ? cfg.cellularAudioQuality : cfg.wifiAudioQuality;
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
          computeAudioPrewarmEnd(aTrack),
          aOrdered.slice(1)
        );
      }
    }
  }

  /** 在卡片点击或 Story 下一条预取时调用，立即并发起飞网络与首帧分片预热 */
  static warmVideo(bvid: string, cid: number, qualityOverride?: number, includeDetail: boolean = true): WarmVideoEntry | null {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return null;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const isCell: boolean = NetUtil.isCellular();
    let qn: number = qualityOverride !== undefined && qualityOverride > 0
      ? qualityOverride
      : (isCell ? cfg.cellularQuality : cfg.wifiQuality);
    if ((qualityOverride === undefined || qualityOverride <= 0) && !isCell &&
      cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() && qn === 120) {
      qn = 125;
    }
    const allowFast: boolean = qualityOverride === undefined || qualityOverride > 32;
    const key: string = PlayPreloadCache.makeKey(cleanBv, cid);
    const now: number = Date.now();
    const existing: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(key);
    if (existing !== undefined && (now - existing.createdAt) < CACHE_TTL_MS) {
      return existing;
    }

    // 同步预启动 127.0.0.1 MPD 监听端口与 rcp HTTP/2 会话
    void LocalMpdServer.shared().warmUp();

    let detailTask: Promise<VideoDetailModel | null> | null = includeDetail ? BiliVideoApi.fetchDetail(cleanBv) : null;
    let streamTask: Promise<PlayStreamBundle | null>;
    let mp4Task: Promise<string> | null = null;

    if (cid > 0) {
      streamTask = BiliVideoApi.fetchPlayUrl(cleanBv, cid, qn).then((bundle: PlayStreamBundle | null) => {
        PlayPreloadCache.prewarmBundle(bundle, qn, allowFast);
        return bundle;
      });
      if (cfg.playerEngine === 'direct_mp4') {
        mp4Task = BiliVideoApi.fetchDirectMp4Url(cleanBv, cid, Math.min(qn, 64));
      }
    } else {
      if (detailTask === null) {
        detailTask = BiliVideoApi.fetchDetail(cleanBv);
      }
      streamTask = detailTask.then((d: VideoDetailModel | null) => {
        if (d !== null && d.cid > 0) {
          return BiliVideoApi.fetchPlayUrl(cleanBv, d.cid, qn).then((bundle: PlayStreamBundle | null) => {
            PlayPreloadCache.prewarmBundle(bundle, qn, allowFast);
            return bundle;
          });
        }
        return null;
      });
    }

    const entry: WarmVideoEntry = {
      bvid: cleanBv,
      cid: cid,
      qn: qn,
      createdAt: now,
      detailTask: detailTask,
      streamTask: streamTask,
      mp4Task: mp4Task
    };
    PlayPreloadCache.entries.set(key, entry);
    PlayPreloadCache.order.push(key);
    while (PlayPreloadCache.order.length > MAX_CACHE_SIZE) {
      const oldKey: string | undefined = PlayPreloadCache.order.shift();
      if (oldKey !== undefined && oldKey !== key) {
        PlayPreloadCache.entries.delete(oldKey);
      }
    }
    return entry;
  }

  /** 将已拉取完成的 detail + stream 直接移交下一页面（如 PlayerPage 自动跳转 StoryPage 零重复请求） */
  static putReady(
    bvid: string,
    cid: number,
    qn: number,
    detail: VideoDetailModel | null,
    stream: PlayStreamBundle
  ): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return;
    }
    const key: string = PlayPreloadCache.makeKey(cleanBv, cid);
    PlayPreloadCache.prewarmBundle(stream, qn, qn > 32);
    const entry: WarmVideoEntry = {
      bvid: cleanBv,
      cid: cid,
      qn: qn,
      createdAt: Date.now(),
      detailTask: detail !== null ? Promise.resolve(detail) : null,
      streamTask: Promise.resolve(stream),
      mp4Task: null
    };
    PlayPreloadCache.entries.set(key, entry);
    PlayPreloadCache.order.push(key);
    while (PlayPreloadCache.order.length > MAX_CACHE_SIZE) {
      const oldKey: string | undefined = PlayPreloadCache.order.shift();
      if (oldKey !== undefined && oldKey !== key) {
        PlayPreloadCache.entries.delete(oldKey);
      }
    }
  }

  /** 取出并消费匹配该视频的预热任务（支持精确 bvid+cid 或仅 bvid 匹配） */
  static take(bvid: string, cid: number): WarmVideoEntry | null {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      return null;
    }
    const now: number = Date.now();
    const exactKey: string = PlayPreloadCache.makeKey(cleanBv, cid);
    let hit: WarmVideoEntry | undefined = PlayPreloadCache.entries.get(exactKey);
    let hitKey: string = exactKey;
    if (hit === undefined && cid > 0) {
      hit = PlayPreloadCache.entries.get(cleanBv);
      hitKey = cleanBv;
    }
    if (hit === undefined) {
      return null;
    }
    PlayPreloadCache.entries.delete(hitKey);
    if ((now - hit.createdAt) > CACHE_TTL_MS) {
      return null;
    }
    return hit;
  }
}
