import {
  AiSummaryItem,
  CommentItem,
  DanmakuItem,
  LiveDanmakuMsg,
  LiveQualityOption,
  LiveSuperChatMsg,
  SponsorSegment,
  PlayerPlaylistKind,
  SubtitleCue,
  SubtitleTrackMeta,
  VideoBgmTrack,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy,
  VideoSeasonEpisode,
  VideoShotInfo,
  VideoViewPoint
} from '../../common/Types';
import { UpCollectionItem } from '../../core/api/BiliUserApi';
import { PlayerHistoryEntry } from './PlayerModels';
import { OfflinePanelOverride } from './PlayerOfflineListPolicy';

export const PIP_SESSION_SNAPSHOT_TTL_MS: number = 30 * 60 * 1000;
export const PIP_SESSION_SNAPSHOT_MAX_ENTRIES: number = 2;
export const PIP_SESSION_VOLATILE_REFRESH_MS: number = 30 * 1000;

export interface PlayerPipSubtitleState {
  subtitleOn: boolean;
  activeSubIdx: number;
  secondarySubIdx: number;
  userPickedManually: boolean;
  globalSubtitleOnAtSave: boolean;
  globalSubtitlePrefAtSave: string;
  playerV2Loaded: boolean;
  tracks: SubtitleTrackMeta[];
  cues: SubtitleCue[];
  secondaryCues: SubtitleCue[];
  asrCues: SubtitleCue[];
  asrTruncated: boolean;
  asrEstimatedTs: boolean;
}

export interface PlayerPipSessionSnapshot {
  key: string;
  savedAt: number;
  bvid: string;
  aid: number;
  cid: number;
  epId: number;
  detail: VideoDetailModel | null;
  related: VideoCardItem[];
  comments: CommentItem[];
  commentServerTotal: number;
  commentSortMode: number;
  commentHasMore: boolean;
  commentClosed: boolean;
  commentFilteredOutCount: number;
  commentPage: number;
  loadedCommentOid: string;
  liked: boolean;
  coined: boolean;
  coinedCount: number;
  coinCountDelta: number;
  faved: boolean;
  watchLater?: boolean;
  likeCount: number;
  shareCount: number;
  bangumiFollowed: boolean;
  bangumiFollowedSeasonId: number;
  bangumiFollowServerSyncedSid: number;
  ownerFollowed: boolean;
  ownerFans: number;
  ownerVideos: number;
  ownerStatsMid: number;
  ownerOfficialVerify?: number;
  ownerCollections: UpCollectionItem[];
  ownerHasLiveReplay: boolean;
  ownerCollectionsMid: number;
  matchedSeriesTitle: string;
  matchedSeriesEpisodes: VideoSeasonEpisode[];
  matchedSeriesCollection: UpCollectionItem | null;
  videoTags: string[];
  videoBgmTracks?: VideoBgmTrack[];
  onlineTotal: string;
  viewPoints: VideoViewPoint[];
  hasOfficialViewPoints: boolean;
  highEnergy: VideoHighEnergy | null;
  videoShot: VideoShotInfo | null;
  danmakus: DanmakuItem[];
  loadedDmSegments: number[];
  sponsorSegments: SponsorSegment[];
  sponsorLoadedKey: string;
  subtitle: PlayerPipSubtitleState;
  aiContextCues: SubtitleCue[];
  aiContextSource: string;
  aiSummary: AiSummaryItem | null;
  activeTab: string;
  dualRightTab: string;
  descExpanded: boolean;
  introChipsExpanded?: boolean;
  introChaptersExpanded?: boolean;
  playlistItems: VideoCardItem[];
  playlistIdx: number;
  playlistTitle?: string;
  playlistKind?: PlayerPlaylistKind;
  videoHistoryStack: PlayerHistoryEntry[];
  switchedInPlace: boolean;
  isVrVideo: boolean;
  vrModeActive: boolean;
  aspectMode: string;
  userOverrodeAspectInVideo: boolean;
  userOverrodeAspectInFullscreen?: boolean;
  audioOnlyMode: boolean;
  localFilePath?: string;
  offlineQualityLabel?: string;
  offlinePanelOverride?: OfflinePanelOverride;
}

/** 独立直播间应用内小窗 <-> 完整直播页会话快照（与点播共用同一有界 LRU / TTL 仓库，消除直播小窗放大后的聊天气泡与主播信息白屏重载）。 */
export interface LivePipSessionSnapshot {
  key: string;
  savedAt: number;
  roomId: number;
  liveRealRoomId: number;
  liveMetaLoadedRoomId: number;
  liveAnchorMid: number;
  liveAnchorName: string;
  liveAnchorFace: string;
  liveRoomTitle: string;
  liveRoomCover: string;
  liveAreaName: string;
  liveAreaId?: number;
  liveParentAreaId?: number;
  ownerFans: number;
  ownerFollowed: boolean;
  ownerHasLiveReplay: boolean;
  liveQualities: LiveQualityOption[];
  currentLiveQn: number;
  livePopularity: number;
  liveDanmakus: LiveDanmakuMsg[];
  liveSuperChats: LiveSuperChatMsg[];
  liveScBannerDismissedId: string;
  liveScDismissedIds: string[];
  danmakuOn: boolean;
  aspectMode: string;
  userOverrodeAspectInFullscreen?: boolean;
  videoMirrored: boolean;
  audioOnlyMode: boolean;
}

export interface ResolvedPipSubtitleRestore {
  subtitleOn: boolean;
  activeSubIdx: number;
  secondarySubIdx: number;
  userPickedManually: boolean;
  preserveCues: boolean;
  needAutoApply: boolean;
}

export function makePipSessionKey(bvid: string, cid: number, roomId: number = 0, epId: number = 0): string {
  if (roomId > 0) {
    return 'live|' + String(roomId);
  }
  if (epId > 0) {
    return 'ep|' + String(epId) + '|' + String(cid);
  }
  return 'bv|' + bvid + '|' + String(cid);
}

/**
 * 结算从小窗还原回完整播放页时的字幕开关与轨道状态：
 * - 若小窗期间用户在全局设置显式拨动了「新视频默认自动开启字幕」，优先响应最新全局开关；
 * - 否则严格保留用户在本视频内的手动选择（特别是手动点击「关闭字幕」后不再被 fetchPlayerV2Meta 自动重新打开）。
 */
export function resolvePipSubtitleRestore(
  saved: PlayerPipSubtitleState,
  curGlobalSubtitleOn: boolean,
  curGlobalSubtitlePref: string
): ResolvedPipSubtitleRestore {
  if (curGlobalSubtitleOn !== saved.globalSubtitleOnAtSave) {
    if (!curGlobalSubtitleOn) {
      return {
        subtitleOn: false,
        activeSubIdx: -1,
        secondarySubIdx: -1,
        userPickedManually: false,
        preserveCues: false,
        needAutoApply: false
      };
    }
    const validPrimary: boolean = saved.activeSubIdx >= 0 && saved.activeSubIdx < saved.tracks.length;
    const validSecondary: boolean = validPrimary &&
      saved.secondarySubIdx >= 0 &&
      saved.secondarySubIdx < saved.tracks.length &&
      saved.secondarySubIdx !== saved.activeSubIdx;
    return {
      subtitleOn: true,
      activeSubIdx: validPrimary ? saved.activeSubIdx : -1,
      secondarySubIdx: validSecondary ? saved.secondarySubIdx : -1,
      userPickedManually: false,
      preserveCues: validPrimary && saved.cues.length > 0,
      needAutoApply: !validPrimary
    };
  }

  if (saved.userPickedManually) {
    if (!saved.subtitleOn || saved.activeSubIdx < 0 || saved.activeSubIdx >= saved.tracks.length) {
      return {
        subtitleOn: false,
        activeSubIdx: -1,
        secondarySubIdx: -1,
        userPickedManually: true,
        preserveCues: false,
        needAutoApply: false
      };
    }
    const validSecondary: boolean = saved.secondarySubIdx >= 0 &&
      saved.secondarySubIdx < saved.tracks.length &&
      saved.secondarySubIdx !== saved.activeSubIdx;
    return {
      subtitleOn: true,
      activeSubIdx: saved.activeSubIdx,
      secondarySubIdx: validSecondary ? saved.secondarySubIdx : -1,
      userPickedManually: true,
      preserveCues: true,
      needAutoApply: false
    };
  }

  if (curGlobalSubtitlePref !== saved.globalSubtitlePrefAtSave && curGlobalSubtitleOn) {
    return {
      subtitleOn: true,
      activeSubIdx: -1,
      secondarySubIdx: -1,
      userPickedManually: false,
      preserveCues: false,
      needAutoApply: true
    };
  }

  const validPrimary: boolean = saved.subtitleOn && saved.activeSubIdx >= 0 && saved.activeSubIdx < saved.tracks.length;
  const validSecondary: boolean = validPrimary &&
    saved.secondarySubIdx >= 0 &&
    saved.secondarySubIdx < saved.tracks.length &&
    saved.secondarySubIdx !== saved.activeSubIdx;
  return {
    subtitleOn: saved.subtitleOn,
    activeSubIdx: validPrimary ? saved.activeSubIdx : -1,
    secondarySubIdx: validSecondary ? saved.secondarySubIdx : -1,
    userPickedManually: false,
    preserveCues: validPrimary,
    needAutoApply: saved.subtitleOn && !validPrimary && !saved.playerV2Loaded
  };
}

/**
 * 判定 fetchPlayerV2Meta 返回后是否允许自动按偏好勾选字幕轨：
 * - 用户已在本视频手动操作过字幕（关闭或指定轨道）时严禁覆盖；
 * - 当前字幕开关已关或已有激活轨道时也不重复覆盖。
 */
export function shouldApplyAutoSubtitleOnMeta(
  userPickedManually: boolean,
  subtitleOn: boolean,
  activeSubIdx: number
): boolean {
  return !userPickedManually && subtitleOn && activeSubIdx < 0;
}

/** 判定小窗还原快照的易变计数（在线人数/赞币藏关系）是否需要后台静默刷新。 */
export function shouldRefreshPipVolatileMeta(
  savedAt: number,
  nowMs: number,
  maxAgeMs: number = PIP_SESSION_VOLATILE_REFRESH_MS
): boolean {
  if (savedAt <= 0 || nowMs <= savedAt) {
    return false;
  }
  return (nowMs - savedAt) >= maxAgeMs;
}

/** 判定直播小窗还原后是否需要向服务端静默刷新主播资料与房间元数据。 */
export function shouldRefreshLivePipMeta(
  hasCompleteAnchorMeta: boolean,
  savedAt: number,
  nowMs: number,
  maxAgeMs: number = PIP_SESSION_VOLATILE_REFRESH_MS
): boolean {
  return !hasCompleteAnchorMeta || shouldRefreshPipVolatileMeta(savedAt, nowMs, maxAgeMs);
}

/**
 * 判定应用内小窗无缝接管场景下，是否应并发拉取详情与次要接口（而非串行 await fetchDetail 阻塞评论/推荐/元信息）。
 */
export function shouldParallelizeAdoptedDetailLoad(
  adoptingLive: boolean,
  hasRestoredDetail: boolean,
  knownCid: number
): boolean {
  return adoptingLive && !hasRestoredDetail && knownCid > 0;
}

export interface NavPushDeferralInput {
  heroActive: boolean;
  windowRotating: boolean;
  isFullscreenTransitionBusy: boolean;
}

/**
 * 判定播放页/直播间在非一镜到底推入（应用内小窗还原、后台听返回、关闭一镜到底或外链直达）时，
 * 是否应预挂起 PageTransitionEngine 推入帧保护：
 * - 在 120Hz 弹簧推入期间延后弹幕画布挂载（含离屏 sprite 预栅格化）、副页签预构建与重复系统 IPC，
 *   待推入落定后分帧提交，消除首帧主线程尖峰与中段掉帧；
 * - 窗口旋转或全屏切向在途时不叠挂，避免与旋转恢复链路互扰。
 */
export function shouldDeferNavPushForPlayer(input: NavPushDeferralInput): boolean {
  return !input.heroActive && !input.windowRotating && !input.isFullscreenTransitionBusy;
}

/**
 * 计算非一镜到底推入保护的兜底释放超时（ms）：
 * 若路由以 animated=false 推入未触发 customNavContentTransition，超时后自动释放挂起项确保零卡死。
 */
export function resolveNavPushGuardTimeoutMs(pushNominalMs: number): number {
  const safeMs: number = Number.isFinite(pushNominalMs) && pushNominalMs > 0 ? Math.round(pushNominalMs) : 400;
  return Math.max(220, Math.min(720, safeMs + 140));
}

/**
 * 判定应用内小窗无缝接管在线播放会话时，是否应跳过同步偏好 JSON 解析与离线文件磁盘存在性检查（`fs.accessSync`）。
 */
export function shouldSkipOfflineProbeOnAdoptedLive(
  adoptingLive: boolean,
  sessionPreferOffline: boolean,
  explicitLocalPath: string,
  restoredLocalPath?: string
): boolean {
  if (!adoptingLive || sessionPreferOffline) {
    return false;
  }
  const hasExplicit: boolean = explicitLocalPath.trim() !== '';
  const hasRestored: boolean = restoredLocalPath !== undefined && restoredLocalPath.trim() !== '';
  return !hasExplicit && !hasRestored;
}

/**
 * 计算播放页简介/评论虚拟列表在不同阶段的安全 `cachedCount`：
 * - 页面推入转场在途（preloadReady=false）收窄至 1，仅保底视口外 1 项避免首帧同步构建多条富文本评论卡造成掉帧；
 * - 转场落定（preloadReady=true）立即恢复原预渲染窗口，保证滑动跟手零白块。
 */
export function resolvePlayerListCachedCount(normalCount: number, preloadReady: boolean): number {
  const safeNormal: number = Number.isFinite(normalCount) && normalCount > 0 ? Math.floor(normalCount) : 1;
  return preloadReady ? safeNormal : Math.min(1, safeNormal);
}

/**
 * 判定系统画中画自动注册（WMS `PiPWindow.create` / `setAutoStartEnabled` IPC）在转场期间是否应延后。
 */
export function shouldDeferAutoSystemPipDuringTransition(enable: boolean, transitionBusy: boolean): boolean {
  return enable && transitionBusy;
}

export interface NavPushGuardHooks {
  bindLifecycle: (onStart: (isPush: boolean) => void, onEnd: (isPush: boolean) => void) => void;
  scheduleGuard: (delayMs: number, fn: () => void) => void;
  cancelGuard: () => void;
  onActiveChange: (active: boolean) => void;
  onSettled: () => void;
  onPopSettled?: () => void;
  isDisposedOrPopped: () => boolean;
}

/**
 * 跨点播播放页（PlayerPage）与直播间（LivePlayerPage）复用的非一镜到底推入帧保护状态机（零 SDK 依赖）：
 * - 统一封装 `PageTransitionEngine` 起止回调绑定、animated=false 超时兜底释放与幂等落定，消除双页重复样板。
 */
export class NavPushTransitionGuard {
  private started: boolean = false;
  private active: boolean = false;

  isActive(): boolean {
    return this.active;
  }

  isStarted(): boolean {
    return this.started;
  }

  arm(input: NavPushDeferralInput, pushNominalMs: number, hooks: NavPushGuardHooks): boolean {
    hooks.cancelGuard();
    this.started = false;
    this.active = false;
    hooks.onActiveChange(false);
    hooks.bindLifecycle(
      (isPush: boolean) => {
        if (!isPush || hooks.isDisposedOrPopped()) {
          return;
        }
        this.started = true;
        hooks.cancelGuard();
        if (!this.active) {
          this.active = true;
          hooks.onActiveChange(true);
        }
      },
      (isPush: boolean) => {
        if (isPush) {
          this.settle(hooks);
        } else if (hooks.onPopSettled !== undefined) {
          hooks.onPopSettled();
        }
      }
    );
    if (!shouldDeferNavPushForPlayer(input)) {
      return false;
    }
    this.active = true;
    hooks.onActiveChange(true);
    hooks.scheduleGuard(resolveNavPushGuardTimeoutMs(pushNominalMs), () => {
      if (!this.started && this.active) {
        this.settle(hooks);
      }
    });
    return true;
  }

  settle(hooks: NavPushGuardHooks): void {
    hooks.cancelGuard();
    this.started = false;
    if (this.active) {
      this.active = false;
      hooks.onActiveChange(false);
    }
    hooks.onSettled();
  }

  reset(cancelGuard: () => void, onActiveChange: (active: boolean) => void): void {
    cancelGuard();
    this.started = false;
    if (this.active) {
      this.active = false;
      onActiveChange(false);
    }
  }
}

/**
 * 应用内小窗 <-> 完整播放页 / 直播间统一会话快照仓库（有界 LRU，仅存内存，自动按 TTL 过期淘汰）：
 * - 点播/番剧：`PlayerPipSessionSnapshot` 消除详情页白屏慢加载与手动关闭字幕失效；
 * - 直播间：`LivePipSessionSnapshot` 消除直播聊天室、SC 列表、画质选项与主播信息的白屏重载。
 */
export class PlayerPipSessionStore {
  private static readonly snapshots: Map<string, PlayerPipSessionSnapshot> = new Map<string, PlayerPipSessionSnapshot>();
  private static readonly order: string[] = [];
  private static readonly liveSnapshots: Map<string, LivePipSessionSnapshot> = new Map<string, LivePipSessionSnapshot>();
  private static readonly liveOrder: string[] = [];

  static saveSnapshot(snap: PlayerPipSessionSnapshot, nowMs: number = Date.now()): void {
    if (snap.key === '') {
      return;
    }
    snap.savedAt = nowMs;
    PlayerPipSessionStore.snapshots.set(snap.key, snap);
    const oldIdx: number = PlayerPipSessionStore.order.indexOf(snap.key);
    if (oldIdx >= 0) {
      PlayerPipSessionStore.order.splice(oldIdx, 1);
    }
    PlayerPipSessionStore.order.push(snap.key);
    while (PlayerPipSessionStore.order.length > PIP_SESSION_SNAPSHOT_MAX_ENTRIES) {
      const oldest: string | undefined = PlayerPipSessionStore.order.shift();
      if (oldest !== undefined && oldest !== snap.key) {
        PlayerPipSessionStore.snapshots.delete(oldest);
      }
    }
  }

  static peekSnapshot(key: string, nowMs: number = Date.now()): PlayerPipSessionSnapshot | null {
    if (key === '') {
      return null;
    }
    const snap: PlayerPipSessionSnapshot | undefined = PlayerPipSessionStore.snapshots.get(key);
    if (snap === undefined) {
      return null;
    }
    if (nowMs > snap.savedAt && (nowMs - snap.savedAt) > PIP_SESSION_SNAPSHOT_TTL_MS) {
      PlayerPipSessionStore.clearSnapshot(key);
      return null;
    }
    return snap;
  }

  static takeSnapshot(key: string, nowMs: number = Date.now()): PlayerPipSessionSnapshot | null {
    const snap: PlayerPipSessionSnapshot | null = PlayerPipSessionStore.peekSnapshot(key, nowMs);
    if (snap !== null) {
      PlayerPipSessionStore.clearSnapshot(key);
    }
    return snap;
  }

  static hasSnapshot(key: string, nowMs: number = Date.now()): boolean {
    return PlayerPipSessionStore.peekSnapshot(key, nowMs) !== null;
  }

  static saveLiveSnapshot(snap: LivePipSessionSnapshot, nowMs: number = Date.now()): void {
    if (snap.key === '') {
      return;
    }
    snap.savedAt = nowMs;
    PlayerPipSessionStore.liveSnapshots.set(snap.key, snap);
    const oldIdx: number = PlayerPipSessionStore.liveOrder.indexOf(snap.key);
    if (oldIdx >= 0) {
      PlayerPipSessionStore.liveOrder.splice(oldIdx, 1);
    }
    PlayerPipSessionStore.liveOrder.push(snap.key);
    while (PlayerPipSessionStore.liveOrder.length > PIP_SESSION_SNAPSHOT_MAX_ENTRIES) {
      const oldest: string | undefined = PlayerPipSessionStore.liveOrder.shift();
      if (oldest !== undefined && oldest !== snap.key) {
        PlayerPipSessionStore.liveSnapshots.delete(oldest);
      }
    }
  }

  static peekLiveSnapshot(key: string, nowMs: number = Date.now()): LivePipSessionSnapshot | null {
    if (key === '') {
      return null;
    }
    const snap: LivePipSessionSnapshot | undefined = PlayerPipSessionStore.liveSnapshots.get(key);
    if (snap === undefined) {
      return null;
    }
    if (nowMs > snap.savedAt && (nowMs - snap.savedAt) > PIP_SESSION_SNAPSHOT_TTL_MS) {
      PlayerPipSessionStore.clearLiveSnapshot(key);
      return null;
    }
    return snap;
  }

  static takeLiveSnapshot(key: string, nowMs: number = Date.now()): LivePipSessionSnapshot | null {
    const snap: LivePipSessionSnapshot | null = PlayerPipSessionStore.peekLiveSnapshot(key, nowMs);
    if (snap !== null) {
      PlayerPipSessionStore.clearLiveSnapshot(key);
    }
    return snap;
  }

  static hasLiveSnapshot(key: string, nowMs: number = Date.now()): boolean {
    return PlayerPipSessionStore.peekLiveSnapshot(key, nowMs) !== null;
  }

  static clearLiveSnapshot(key?: string): void {
    if (key === undefined || key === '') {
      PlayerPipSessionStore.liveSnapshots.clear();
      PlayerPipSessionStore.liveOrder.length = 0;
      return;
    }
    PlayerPipSessionStore.liveSnapshots.delete(key);
    const idx: number = PlayerPipSessionStore.liveOrder.indexOf(key);
    if (idx >= 0) {
      PlayerPipSessionStore.liveOrder.splice(idx, 1);
    }
  }

  static clearSnapshot(key?: string): void {
    if (key === undefined || key === '') {
      PlayerPipSessionStore.snapshots.clear();
      PlayerPipSessionStore.order.length = 0;
      PlayerPipSessionStore.clearLiveSnapshot();
      return;
    }
    PlayerPipSessionStore.snapshots.delete(key);
    const idx: number = PlayerPipSessionStore.order.indexOf(key);
    if (idx >= 0) {
      PlayerPipSessionStore.order.splice(idx, 1);
    }
    PlayerPipSessionStore.clearLiveSnapshot(key);
  }
}
