import {
  OfflineCacheItem,
  PlayerRouteParam,
  SubtitleCue,
  VideoCardItem,
  VideoDetailModel,
  VideoPagePart,
  VideoSeasonEpisode
} from '../../common/Types';
import { bvToAv } from '../net/Md5';

export const OFFLINE_CACHED_SUBTITLE_TRACK_ID: string = '__offline_cached__';
export const OFFLINE_CACHED_SUBTITLE_TRACK_URL: string = '__offline_cached__';

export type OfflinePlaybackReason =
  | 'explicit'
  | 'offline_auto'
  | 'online_failed_fallback'
  | 'missing_file'
  | 'online';

export interface OfflinePlaybackResolveInput {
  explicitFilePath?: string;
  preferOffline?: boolean;
  bvid: string;
  cid: number;
  epId?: number;
  caches: OfflineCacheItem[];
  isFileReady: (filePath: string) => boolean;
  networkConnected: boolean;
  onlineFailed: boolean;
}

export interface OfflinePlaybackDecision {
  shouldPlayLocal: boolean;
  localFilePath: string;
  qualityLabel: string;
  matchedItem: OfflineCacheItem | null;
  missingExplicitFile: boolean;
  reason: OfflinePlaybackReason;
}

/**
 * 判断媒体地址是否指向本机应用沙箱路径（绝对路径或 file:// URI）：
 * - 明确排除 // 协议相对网络地址、http://、https://、fd://。
 */
export function isLocalMediaSource(rawUrl: string): boolean {
  const trimmed: string = rawUrl.trim();
  if (trimmed === '') {
    return false;
  }
  if (trimmed.startsWith('file://')) {
    return true;
  }
  return trimmed.startsWith('/') && !trimmed.startsWith('//');
}

/**
 * 将本地媒体路径规范化为可传给 fileIo.openSync 的应用沙箱绝对路径：
 * - file:///data/storage/... -> /data/storage/...
 * - /data/storage/... -> /data/storage/...
 * - 非本地地址返回空串。
 */
export function normalizeLocalFilePath(rawUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed === '') {
    return '';
  }
  if (trimmed.startsWith('file://')) {
    const rest: string = trimmed.slice(7);
    if (rest === '') {
      return '';
    }
    return rest.startsWith('/') ? rest : ('/' + rest);
  }
  if (trimmed.startsWith('/') && !trimmed.startsWith('//')) {
    return trimmed;
  }
  return '';
}

/**
 * 将只读打开的文件描述符拼装为鸿蒙 AVPlayer 官方支持的 fd:// URI。
 */
export function buildLocalFdUrl(fd: number): string {
  if (!Number.isFinite(fd) || fd < 0) {
    return '';
  }
  return 'fd://' + String(Math.floor(fd));
}

/**
 * 判断当前路由是否属于显式离线缓存入口（需跳过网络预热与拉流阻塞）。
 */
export function shouldSkipNetworkWarmupForRoute(param: PlayerRouteParam): boolean {
  if (param.preferOffline === true) {
    return true;
  }
  return param.localFilePath !== undefined && normalizeLocalFilePath(param.localFilePath) !== '';
}

/**
 * 判断当前 AvPlayerController 是否处于本地沙箱文件播放态：
 * 播中自愈时必须跳过 LocalMpdServer 代理重启、CDN 节点降权与在线 playurl 刷新。
 */
export function shouldAllowLocalPlaybackRecoverySkipApi(currentDashMode: string): boolean {
  return currentDashMode === 'local';
}

function isSameNormalizedPath(a: string, b: string): boolean {
  const na: string = normalizeLocalFilePath(a);
  const nb: string = normalizeLocalFilePath(b);
  return na !== '' && nb !== '' && na === nb;
}

function matchesCacheIdentity(item: OfflineCacheItem, bvid: string, epId: number): boolean {
  const cleanBvid: string = bvid.trim();
  const cleanEpId: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
  if (cleanBvid !== '' && item.bvid === cleanBvid) {
    return true;
  }
  if (cleanEpId > 0) {
    if ((item.epId ?? 0) === cleanEpId) {
      return true;
    }
    if (item.bvid === ('ep' + String(cleanEpId))) {
      return true;
    }
  }
  return false;
}

/**
 * 按优先级在离线缓存列表中精准匹配目标视频/分P/番剧：
 * 1. 显式路径完全一致；
 * 2. (bvid 或 epId) + cid 精确命中；
 * 3. cid 未知或 0 时按 (bvid 或 epId) 命中（多 P 取最小 partIndex）；
 * 4. 仅 cid > 0 且 bvid/epId 缺失时兜底按 cid 精确命中。
 */
export function matchOfflineCacheItem(
  caches: OfflineCacheItem[],
  bvid: string,
  cid: number,
  epId: number = 0,
  explicitFilePath: string = ''
): OfflineCacheItem | null {
  if (caches.length === 0) {
    return null;
  }
  const cleanPath: string = normalizeLocalFilePath(explicitFilePath);
  if (cleanPath !== '') {
    for (let i = 0; i < caches.length; i++) {
      if (isSameNormalizedPath(caches[i].filePath, cleanPath)) {
        return caches[i];
      }
    }
  }
  const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
  const cleanBvid: string = bvid.trim();
  const cleanEpId: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;

  if (cleanCid > 0 && (cleanBvid !== '' || cleanEpId > 0)) {
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].cid === cleanCid && matchesCacheIdentity(caches[i], cleanBvid, cleanEpId)) {
        return caches[i];
      }
    }
  }

  if (cleanCid <= 0 && (cleanBvid !== '' || cleanEpId > 0)) {
    let best: OfflineCacheItem | null = null;
    for (let i = 0; i < caches.length; i++) {
      const it: OfflineCacheItem = caches[i];
      if (!matchesCacheIdentity(it, cleanBvid, cleanEpId)) {
        continue;
      }
      if (best === null) {
        best = it;
      } else {
        const bestPart: number = best.partIndex ?? 0;
        const curPart: number = it.partIndex ?? 0;
        if (curPart > 0 && (bestPart <= 0 || curPart < bestPart)) {
          best = it;
        }
      }
    }
    if (best !== null) {
      return best;
    }
  }

  if (cleanCid > 0 && cleanBvid === '' && cleanEpId <= 0) {
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].cid === cleanCid) {
        return caches[i];
      }
    }
  }
  return null;
}

/**
 * 仲裁当前播放会话是否应直接播放本地离线缓存文件：
 * - 显式离线入口（从离线缓存页/我的缓存预览/离线连播进入）：始终优先播本地，不等待任何网络请求；
 *   若显式文件已缺失，则显式回报 missing_file 供上层断网报清晰错误或联网兜底；
 * - 常规在线入口（历史/首页/收藏等）：断网时或弱网在线拉流失败时，自动无缝回落至已缓存的本地 MP4。
 */
export function resolveOfflinePlaybackCandidate(input: OfflinePlaybackResolveInput): OfflinePlaybackDecision {
  const explicitPath: string = normalizeLocalFilePath(input.explicitFilePath ?? '');
  const isExplicitOffline: boolean = input.preferOffline === true || explicitPath !== '';
  const matched: OfflineCacheItem | null = matchOfflineCacheItem(
    input.caches,
    input.bvid,
    input.cid,
    input.epId ?? 0,
    explicitPath
  );

  if (isExplicitOffline) {
    if (explicitPath !== '' && input.isFileReady(explicitPath)) {
      return {
        shouldPlayLocal: true,
        localFilePath: explicitPath,
        qualityLabel: matched !== null ? matched.qualityLabel : '',
        matchedItem: matched,
        missingExplicitFile: false,
        reason: 'explicit'
      };
    }
    const matchedPath: string = matched !== null ? normalizeLocalFilePath(matched.filePath) : '';
    if (matchedPath !== '' && input.isFileReady(matchedPath)) {
      return {
        shouldPlayLocal: true,
        localFilePath: matchedPath,
        qualityLabel: matched !== null ? matched.qualityLabel : '',
        matchedItem: matched,
        missingExplicitFile: false,
        reason: 'explicit'
      };
    }
    return {
      shouldPlayLocal: false,
      localFilePath: '',
      qualityLabel: matched !== null ? matched.qualityLabel : '',
      matchedItem: matched,
      missingExplicitFile: true,
      reason: 'missing_file'
    };
  }

  if (!input.networkConnected || input.onlineFailed) {
    const matchedPath: string = matched !== null ? normalizeLocalFilePath(matched.filePath) : '';
    if (matchedPath !== '' && input.isFileReady(matchedPath)) {
      return {
        shouldPlayLocal: true,
        localFilePath: matchedPath,
        qualityLabel: matched !== null ? matched.qualityLabel : '',
        matchedItem: matched,
        missingExplicitFile: false,
        reason: !input.networkConnected ? 'offline_auto' : 'online_failed_fallback'
      };
    }
  }

  return {
    shouldPlayLocal: false,
    localFilePath: '',
    qualityLabel: matched !== null ? matched.qualityLabel : '',
    matchedItem: matched,
    missingExplicitFile: false,
    reason: 'online'
  };
}

/**
 * 将单条离线缓存元数据转为携带本地文件上下文的 VideoCardItem（供离线连播队列与小窗切集共享）。
 */
export function buildVideoCardFromOfflineCache(item: OfflineCacheItem): VideoCardItem {
  const cleanEpId: number = (item.epId ?? 0) > 0 ? Math.floor(item.epId ?? 0) : 0;
  return {
    id: 'off_' + item.bvid + '_' + String(item.cid),
    bvid: item.bvid,
    aid: bvToAv(item.bvid),
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    ownerName: item.ownerName,
    ownerMid: 0,
    ownerFace: '',
    viewCount: 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: item.durationSec,
    pubdate: 0,
    tname: '离线缓存',
    badgeText: item.qualityLabel,
    isLive: false,
    roomId: 0,
    progressSec: 0,
    epId: cleanEpId > 0 ? cleanEpId : undefined,
    localFilePath: item.filePath,
    preferOffline: true,
    offlineQualityLabel: item.qualityLabel
  };
}

/**
 * 离线缓存页与我的缓存预览共享的播放页路由构造器：
 * - 全量透传 localFilePath、preferOffline、offlineQualityLabel 与离线连播列表；
 * - 强制走 PlayerPage 避免竖屏缓存误跳在线 Story。
 */
export function buildPlayerRouteFromOfflineCache(
  list: OfflineCacheItem[],
  startIdx: number,
  resumeStartMs?: number
): PlayerRouteParam | null {
  if (list.length === 0) {
    return null;
  }
  const cards: VideoCardItem[] = [];
  for (let i = 0; i < list.length; i++) {
    cards.push(buildVideoCardFromOfflineCache(list[i]));
  }
  const idx: number = Math.max(0, Math.min(cards.length - 1, Math.floor(startIdx)));
  const target: OfflineCacheItem = list[idx];
  const card: VideoCardItem = cards[idx];
  const validResume: number | undefined = resumeStartMs !== undefined && Number.isFinite(resumeStartMs) && resumeStartMs > 0
    ? Math.floor(resumeStartMs)
    : undefined;
  const targetGt: string | undefined = target.groupTitle;
  let sharedGroupTitle: string = targetGt !== undefined ? targetGt.trim() : '';
  if (sharedGroupTitle !== '' && list.length > 1) {
    for (let i = 0; i < list.length; i++) {
      const rawGt: string | undefined = list[i].groupTitle;
      const gt: string = rawGt !== undefined ? rawGt.trim() : '';
      if (gt !== sharedGroupTitle) {
        sharedGroupTitle = '';
        break;
      }
    }
  }
  return {
    bvid: card.bvid,
    aid: card.aid,
    cid: card.cid,
    title: card.title,
    cover: card.cover,
    ownerName: card.ownerName,
    ownerMid: 0,
    ownerFace: '',
    duration: card.duration,
    startMs: validResume,
    startMsIsAutoResume: validResume !== undefined ? true : undefined,
    isLive: false,
    roomId: 0,
    epId: (target.epId ?? 0) > 0 ? target.epId : undefined,
    playlist: cards,
    playlistIndex: idx,
    playlistTitle: sharedGroupTitle !== '' ? sharedGroupTitle : '离线缓存',
    playlistKind: 'offline',
    forcePlayerPage: true,
    localFilePath: target.filePath,
    preferOffline: true,
    offlineQualityLabel: target.qualityLabel
  };
}

function collectCachedGroupSiblings(target: OfflineCacheItem, allCaches: OfflineCacheItem[]): OfflineCacheItem[] {
  const gk: string = (target.groupKey ?? '').trim();
  const groupId: string = gk !== '' ? gk : ('bvid:' + target.bvid);
  const siblings: OfflineCacheItem[] = [];
  for (let i = 0; i < allCaches.length; i++) {
    const it: OfflineCacheItem = allCaches[i];
    const itGk: string = (it.groupKey ?? '').trim();
    const itGroupId: string = itGk !== '' ? itGk : ('bvid:' + it.bvid);
    if (itGroupId === groupId) {
      siblings.push(it);
    }
  }
  siblings.sort((a: OfflineCacheItem, b: OfflineCacheItem) => {
    const ia: number = a.partIndex ?? 0;
    const ib: number = b.partIndex ?? 0;
    if (ia > 0 && ib > 0 && ia !== ib) {
      return ia - ib;
    }
    return a.createdAt - b.createdAt;
  });
  return siblings;
}

/**
 * 为本地离线缓存会话构建完整可用的简介详情模型：
 * - 断网时立即展示标题、UP 主、时长与离线缓存说明，绝不卡白屏；
 * - 若同一多 P 或合集下已缓存多个分集，自动填充 pages / seasonEpisodes 支持播放页内离线选集切换。
 */
export function buildOfflineVideoDetail(
  item: OfflineCacheItem | null,
  bvid: string,
  aid: number,
  cid: number,
  fallbackTitle: string,
  fallbackCover: string,
  fallbackOwner: string,
  fallbackDurationSec: number,
  allCaches: OfflineCacheItem[] = []
): VideoDetailModel {
  const resolvedBvid: string = bvid !== '' ? bvid : (item !== null ? item.bvid : '');
  const resolvedCid: number = cid > 0 ? cid : (item !== null ? item.cid : 0);
  const resolvedAid: number = aid > 0 ? Math.floor(aid) : bvToAv(resolvedBvid);
  const resolvedTitle: string = (item !== null && item.title !== '') ? item.title : fallbackTitle;
  const resolvedCover: string = (item !== null && item.cover !== '') ? item.cover : fallbackCover;
  const resolvedOwner: string = (item !== null && item.ownerName !== '') ? item.ownerName : fallbackOwner;
  const resolvedDur: number = (item !== null && item.durationSec > 0) ? item.durationSec : fallbackDurationSec;
  const qLabel: string = item !== null ? item.qualityLabel.trim() : '';

  const pages: VideoPagePart[] = [];
  let seasonTitle: string | undefined = undefined;
  let seasonEpisodes: VideoSeasonEpisode[] | undefined = undefined;

  if (item !== null && allCaches.length > 1) {
    const siblings: OfflineCacheItem[] = collectCachedGroupSiblings(item, allCaches);
    if (siblings.length > 1) {
      let sameBvidAll: boolean = true;
      for (let i = 0; i < siblings.length; i++) {
        if (siblings[i].bvid !== resolvedBvid) {
          sameBvidAll = false;
          break;
        }
      }
      if (sameBvidAll) {
        for (let i = 0; i < siblings.length; i++) {
          const sib: OfflineCacheItem = siblings[i];
          const pNo: number = (sib.partIndex ?? 0) > 0 ? (sib.partIndex ?? 1) : (i + 1);
          const pTitle: string = (sib.partTitle ?? '').trim() !== '' ? (sib.partTitle ?? '').trim() : sib.title;
          pages.push({
            cid: sib.cid,
            page: pNo,
            part: pTitle,
            duration: sib.durationSec,
            firstFrame: sib.cover
          });
        }
      } else {
        const gt: string = (item.groupTitle ?? '').trim();
        seasonTitle = gt !== '' ? (gt + '（已缓存）') : '离线缓存合集';
        const eps: VideoSeasonEpisode[] = [];
        for (let i = 0; i < siblings.length; i++) {
          const sib: OfflineCacheItem = siblings[i];
          const epObj: VideoSeasonEpisode = {
            aid: bvToAv(sib.bvid),
            bvid: sib.bvid,
            cid: sib.cid,
            epId: sib.epId,
            title: (sib.partTitle ?? '').trim() !== '' ? (sib.partTitle ?? '').trim() : sib.title,
            cover: sib.cover,
            duration: sib.durationSec,
            badge: sib.qualityLabel !== '' ? sib.qualityLabel : undefined
          };
          eps.push(epObj);
        }
        seasonEpisodes = eps;
      }
    }
  }

  return {
    bvid: resolvedBvid,
    aid: resolvedAid,
    cid: resolvedCid,
    title: resolvedTitle,
    desc: qLabel !== '' ? ('正在播放本地离线缓存（' + qLabel + '）') : '正在播放本地离线缓存',
    cover: resolvedCover,
    duration: resolvedDur,
    pubdate: item !== null && item.createdAt > 0 ? Math.floor(item.createdAt / 1000) : 0,
    tname: '离线缓存',
    ownerMid: 0,
    ownerName: resolvedOwner,
    ownerFace: '',
    viewCount: 0,
    danmakuCount: 0,
    replyCount: 0,
    favoriteCount: 0,
    coinCount: 0,
    shareCount: 0,
    likeCount: 0,
    pages: pages,
    seasonTitle: seasonTitle,
    seasonEpisodes: seasonEpisodes,
    epId: item !== null && (item.epId ?? 0) > 0 ? item.epId : undefined
  };
}

/**
 * 安全解析离线缓存保存的字幕 JSON（OfflineCacheItem.subtitleCuesJson）。
 */
export function parseCachedSubtitleCues(rawJson: string | undefined): SubtitleCue[] {
  if (rawJson === undefined) {
    return [];
  }
  const trimmed: string = rawJson.trim();
  if (trimmed === '' || !trimmed.startsWith('[')) {
    return [];
  }
  try {
    const arr = JSON.parse(trimmed) as SubtitleCue[];
    if (!Array.isArray(arr) || arr.length === 0) {
      return [];
    }
    const out: SubtitleCue[] = [];
    for (let i = 0; i < arr.length; i++) {
      const it: SubtitleCue = arr[i];
      if (it === null || it === undefined) {
        continue;
      }
      const fromSec: number = Number(it.fromSec);
      const toSec: number = Number(it.toSec);
      const content: string = typeof it.content === 'string' ? it.content : '';
      if (Number.isFinite(fromSec) && Number.isFinite(toSec) && toSec >= fromSec && content !== '') {
        out.push({ fromSec: fromSec, toSec: toSec, content: content });
      }
    }
    out.sort((a: SubtitleCue, b: SubtitleCue) => a.fromSec - b.fromSec);
    return out;
  } catch (_e) {
    return [];
  }
}

/**
 * 解析播放页顶栏/全屏清晰的胶囊文案（严格 2 字短标签避免小屏溢出）。
 */
export function resolvePlayerQualityBadgeText(
  audioOnlyMode: boolean,
  isPlayingOffline: boolean,
  fallbackOnlineBadge: string
): string {
  if (audioOnlyMode) {
    return '音频';
  }
  if (isPlayingOffline) {
    return '离线';
  }
  return fallbackOnlineBadge;
}

/**
 * 将缓存元数据中的画质短标签映射为 B 站 qn 数值（供展示与回退清晰度参考）。
 */
export function parseQualityNumberFromLabel(label: string): number {
  const upper: string = label.trim().toUpperCase();
  if (upper === '') {
    return 0;
  }
  if (upper.indexOf('8K') >= 0) {
    return 127;
  }
  if (upper.indexOf('杜比') >= 0 || upper.indexOf('DOLBY') >= 0) {
    return 126;
  }
  if (upper.indexOf('HDR') >= 0) {
    return 125;
  }
  if (upper.indexOf('4K') >= 0) {
    return 120;
  }
  if (upper.indexOf('1080P60') >= 0 || upper.indexOf('60帧') >= 0) {
    return 116;
  }
  if (upper.indexOf('1080P+') >= 0 || upper.indexOf('高码') >= 0) {
    return 112;
  }
  if (upper.indexOf('1080') >= 0) {
    return 80;
  }
  if (upper.indexOf('720P60') >= 0) {
    return 74;
  }
  if (upper.indexOf('720') >= 0) {
    return 64;
  }
  if (upper.indexOf('480') >= 0) {
    return 32;
  }
  if (upper.indexOf('360') >= 0) {
    return 16;
  }
  return 0;
}

export interface OfflineSessionHydration {
  bvid: string;
  cid: number;
  qualityLabel: string;
  parsedQn: number;
  detail: VideoDetailModel;
  durationSec: number;
  cachedSubtitleCues: SubtitleCue[];
  toastText: string;
}

/**
 * 一次性计算本地离线会话所需的元数据、分P/合集详情、离线缓存字幕与状态提示文案，
 * 将纯计算完全下沉出 PlayerPage，保持宿主仅做薄状态同步与播放触发。
 */
export function prepareOfflineSessionHydration(
  decision: OfflinePlaybackDecision,
  allCaches: OfflineCacheItem[],
  bvid: string,
  preferredCid: number,
  currentCid: number,
  resolvedAid: number,
  param: PlayerRouteParam
): OfflineSessionHydration {
  const matched: OfflineCacheItem | null = decision.matchedItem;
  const resolvedCid: number = preferredCid > 0
    ? preferredCid
    : (currentCid > 0 ? currentCid : (matched !== null ? matched.cid : 0));
  const resolvedBvid: string = bvid !== '' ? bvid : (matched !== null ? matched.bvid : param.bvid);
  const qualityLabel: string = decision.qualityLabel !== ''
    ? decision.qualityLabel
    : (param.offlineQualityLabel ?? '');
  const detail: VideoDetailModel = buildOfflineVideoDetail(
    matched,
    resolvedBvid,
    resolvedAid,
    resolvedCid,
    param.title !== '' ? param.title : resolvedBvid,
    param.cover,
    param.ownerName,
    param.duration,
    allCaches
  );
  const durationSec: number = matched !== null && matched.durationSec > 0
    ? matched.durationSec
    : (detail.duration > 0 ? detail.duration : param.duration);
  const cachedSubtitleCues: SubtitleCue[] = matched !== null ? parseCachedSubtitleCues(matched.subtitleCuesJson) : [];
  let toastText: string = '';
  if (decision.reason === 'offline_auto') {
    toastText = '当前无网络，已自动播放本地离线缓存';
  } else if (decision.reason === 'online_failed_fallback') {
    toastText = '网络不可用，已切换至本地离线缓存播放';
  }
  return {
    bvid: resolvedBvid,
    cid: resolvedCid,
    qualityLabel: qualityLabel,
    parsedQn: parseQualityNumberFromLabel(qualityLabel),
    detail: detail,
    durationSec: durationSec,
    cachedSubtitleCues: cachedSubtitleCues,
    toastText: toastText
  };
}
