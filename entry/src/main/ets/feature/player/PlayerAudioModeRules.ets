/**
 * 播放页「听视频 / 转为听音乐」纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一收口顶栏听音乐快捷按钮可见性、单击/长按落点仲裁（页内听视频 vs 直达听音乐页）；
 * - 统一收口「记住仅音频播放模式」的初始态解析与自动全屏 / Story 重定向抑制规则；
 * - 统一收口视频移交全局「听」引擎时的队列构建（既有播放列表 > 多 P 分集 > UP 主合集 > 单视频）与全屏退出延后开页时长。
 */

import { VideoCardItem, VideoPagePart, VideoSeasonEpisode } from '../../common/Types';

export type PlayerAudioQuickTarget = 'in_player' | 'music_page';
export type PlayerQuickAudioAction = 'none' | 'toggle_in_player' | 'open_music_page';

export const PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER: PlayerAudioQuickTarget = 'in_player';
export const PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE: PlayerAudioQuickTarget = 'music_page';
export const PLAYER_AUDIO_QUICK_TARGETS: PlayerAudioQuickTarget[] = [
  PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
  PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE
];

export interface AudioHandoffQueueResult {
  cards: VideoCardItem[];
  index: number;
}

export function normalizePlayerAudioQuickTarget(raw: string): PlayerAudioQuickTarget {
  return raw === PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE
    ? PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE
    : PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER;
}

export function playerAudioQuickTargetLabel(raw: string): string {
  const mode: PlayerAudioQuickTarget = normalizePlayerAudioQuickTarget(raw);
  if (mode === PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE) {
    return '一键转听音乐页（大封面 / 歌词 / 队列）';
  }
  return '留在本页听视频（可边听边刷评论，默认）';
}

export function playerAudioQuickTargetShortLabel(raw: string): string {
  const mode: PlayerAudioQuickTarget = normalizePlayerAudioQuickTarget(raw);
  return mode === PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE ? '转听音乐页' : '本页听视频';
}

/** 播放页 / Story 顶栏听音乐快捷按钮仅在非直播且用户主动开启设置开关时显示（默认关闭保留简洁顶栏） */
export function playerShouldShowQuickAudioBtn(isLive: boolean, quickAudioBtnOn: boolean): boolean {
  return !isLive && quickAudioBtnOn;
}

/**
 * 顶栏耳机快捷按钮交互仲裁：
 * - 已处于页内「听视频」态时：轻点一键恢复视频画面，长按转入全屏听音乐页（支持时）；
 * - 正常画面态时：轻点执行用户设定的默认落点（本页听视频 / 转听音乐页），长按临时走另一落点；
 * - 若当前内容不具备转听音乐页条件（如无 bvid 且无可用缓存流），自动回退至页内听视频。
 */
export function playerResolveQuickAudioAction(
  trigger: 'tap' | 'long_press',
  isLive: boolean,
  audioOnlyMode: boolean,
  target: string,
  canOpenMusicPage: boolean
): PlayerQuickAudioAction {
  if (isLive) {
    return 'none';
  }
  if (audioOnlyMode) {
    if (trigger === 'long_press' && canOpenMusicPage) {
      return 'open_music_page';
    }
    return 'toggle_in_player';
  }
  const norm: PlayerAudioQuickTarget = normalizePlayerAudioQuickTarget(target);
  const wantMusicPage: boolean = trigger === 'tap'
    ? norm === PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE
    : norm !== PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE;
  if (wantMusicPage && canOpenMusicPage) {
    return 'open_music_page';
  }
  return 'toggle_in_player';
}

/**
 * 进入新播放页时解析初始「仅音频」状态：
 * - 直播间始终为 false；
 * - 从听音乐页点击「看视频」（forceVideoMode === true）始终恢复画面（false）；
 * - 未开启「记住仅音频播放模式」（默认关闭）时始终保持既有行为（false）；
 * - 开启记忆开关时延续上次记录的纯音频态。
 */
export function playerResolveInitialAudioOnlyMode(
  isLive: boolean,
  forceVideoMode: boolean,
  rememberSettingOn: boolean,
  rememberedAudioOnly: boolean
): boolean {
  if (isLive || forceVideoMode || !rememberSettingOn) {
    return false;
  }
  return rememberedAudioOnly;
}

/** 记住纯音频态起播时不自动强拉横屏全屏，方便直接锁屏收听或浏览评论/简介 */
export function playerShouldAllowAutoFullscreenWithAudioOnly(audioOnlyMode: boolean): boolean {
  return !audioOnlyMode;
}

/** 记住纯音频态起播时不自动重定向至竖屏视频 Story 流 */
export function playerShouldAllowAutoStoryWithAudioOnly(audioOnlyMode: boolean): boolean {
  return !audioOnlyMode;
}

/** 当前播放页内容是否支持无缝移交全局「听音乐」引擎（直播间与既无 bvid 又无预载流的内容走页内降级） */
export function playerCanHandoffToMusicPage(
  isLive: boolean,
  bvid: string,
  hasPreloadedStream: boolean
): boolean {
  if (isLive) {
    return false;
  }
  return bvid.trim() !== '' || hasPreloadedStream;
}

/** 从横屏/竖屏全屏转入独立听音乐页时预留系统旋转收束窗口，避免半旋态弹出全屏音乐封面 */
export function playerAudioHandoffOpenMusicDelayMs(wasFullscreen: boolean): number {
  return wasFullscreen ? 180 : 0;
}

/**
 * 为视频页移交「听音乐」构建连续听单队列：
 * 1. 已有外部播放列表（如收藏夹/稍后再看/歌单续看）优先完整保留；
 * 2. 多 P 稿件自动展开全部有效分 P 为专辑曲目并定位当前 cid；
 * 3. 非番剧 UP 主合集自动展开全部带 bvid 的合集曲目并定位当前项；
 * 4. 其余单视频回退为单曲队列。
 */
export function playerBuildAudioHandoffQueue(
  currentCard: VideoCardItem,
  currentCid: number,
  playlistItems: VideoCardItem[],
  playlistIdx: number,
  pages: VideoPagePart[],
  seasonEpisodes: VideoSeasonEpisode[],
  isBangumi: boolean,
  seasonTitle: string
): AudioHandoffQueueResult {
  if (playlistItems.length > 0) {
    const cards: VideoCardItem[] = playlistItems.slice();
    let idx: number = -1;
    if (playlistIdx >= 0 && playlistIdx < cards.length && cards[playlistIdx].bvid === currentCard.bvid) {
      idx = playlistIdx;
    }
    if (idx < 0) {
      for (let i = 0; i < cards.length; i++) {
        if (cards[i].bvid === currentCard.bvid &&
          (currentCid <= 0 || cards[i].cid === currentCid || cards[i].cid <= 0)) {
          idx = i;
          break;
        }
      }
    }
    if (idx < 0) {
      cards.unshift(currentCard);
      idx = 0;
    }
    return { cards: cards, index: idx };
  }

  if (pages.length > 1 && currentCard.bvid !== '') {
    const cards: VideoCardItem[] = [];
    let matchedIdx: number = 0;
    for (let i = 0; i < pages.length; i++) {
      const p: VideoPagePart = pages[i];
      if (p.cid <= 0) {
        continue;
      }
      const partName: string = p.part.trim();
      const title: string = partName !== '' ? partName : (currentCard.title + ' P' + String(p.page));
      cards.push({
        id: 'ap_' + currentCard.bvid + '_' + String(p.cid),
        bvid: currentCard.bvid,
        aid: currentCard.aid,
        cid: p.cid,
        title: title,
        cover: currentCard.cover,
        ownerName: currentCard.ownerName,
        ownerMid: currentCard.ownerMid,
        ownerFace: currentCard.ownerFace,
        viewCount: currentCard.viewCount,
        danmakuCount: 0,
        likeCount: 0,
        duration: p.duration > 0 ? p.duration : currentCard.duration,
        pubdate: currentCard.pubdate,
        tname: currentCard.title,
        badgeText: 'P' + String(p.page),
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
      if (p.cid === currentCid) {
        matchedIdx = cards.length - 1;
      }
    }
    if (cards.length > 1) {
      return { cards: cards, index: matchedIdx };
    }
  }

  if (!isBangumi && seasonEpisodes.length > 1) {
    const cards: VideoCardItem[] = [];
    let matchedIdx: number = 0;
    const tag: string = seasonTitle.trim() !== '' ? seasonTitle.trim() : '合集';
    for (let i = 0; i < seasonEpisodes.length; i++) {
      const ep: VideoSeasonEpisode = seasonEpisodes[i];
      if (ep.bvid === '') {
        continue;
      }
      cards.push({
        id: 'as_' + ep.bvid + '_' + String(ep.cid),
        bvid: ep.bvid,
        aid: ep.aid,
        cid: ep.cid,
        title: ep.title !== '' ? ep.title : currentCard.title,
        cover: ep.cover !== '' ? ep.cover : currentCard.cover,
        ownerName: currentCard.ownerName,
        ownerMid: currentCard.ownerMid,
        ownerFace: currentCard.ownerFace,
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: ep.duration > 0 ? ep.duration : 0,
        pubdate: 0,
        tname: tag,
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
      if (ep.bvid === currentCard.bvid && (currentCid <= 0 || ep.cid === currentCid || ep.cid <= 0)) {
        matchedIdx = cards.length - 1;
      }
    }
    if (cards.length > 1) {
      return { cards: cards, index: matchedIdx };
    }
  }

  return { cards: [currentCard], index: 0 };
}

export type AutoBgListenLeaveAction = 'none' | 'handoff_playing' | 'handoff_paused';

export interface AutoBgListenLeaveInput {
  autoBgListenOnLeave: boolean;
  bgPlayEnabled: boolean;
  isLive: boolean;
  canHandoff: boolean;
  remoteCastActive: boolean;
  dataSaverOrCellularHold: boolean;
  hasPlayError: boolean;
  wasPlaying: boolean;
  completedAtEnd: boolean;
  hasLoadedProgressOrMedia: boolean;
}

/**
 * 离开视频详情页返回应用内其他界面时的「自动后台听视频」仲裁（#617）：
 * - 默认关闭（autoBgListenOnLeave=false）严格维持既有退页行为；
 * - 开启且具备可交接媒体、非直播/非投屏/非阻断/非已播完状态时，自动移交全局「听」引擎并拉起听视频播控；
 * - 是否继续播放严格受原有「后台播放」（bgPlayEnabled）开关与离开前播放态联合控制：
 *   bgPlay=true 且离开前在播 -> handoff_playing（无缝续听）；
 *   bgPlay=false 或离开前已暂停 -> handoff_paused（低功耗暂停挂起，一点即播）。
 */
export function playerResolveAutoBgListenOnLeave(input: AutoBgListenLeaveInput): AutoBgListenLeaveAction {
  if (
    !input.autoBgListenOnLeave ||
    input.isLive ||
    !input.canHandoff ||
    input.remoteCastActive ||
    input.dataSaverOrCellularHold ||
    input.hasPlayError ||
    !input.hasLoadedProgressOrMedia
  ) {
    return 'none';
  }
  if (input.completedAtEnd && !input.wasPlaying) {
    return 'none';
  }
  return (input.bgPlayEnabled && input.wasPlaying) ? 'handoff_playing' : 'handoff_paused';
}

export type AutoBgListenSystemBgAction = 'none' | 'switch_audio_playing' | 'suspend_audio_paused';

export interface AutoBgListenSystemBgInput {
  autoBgListenOnLeave: boolean;
  bgPlayEnabled: boolean;
  isLive: boolean;
  alreadyAudioOnly: boolean;
  autoBgListenSystemBgActive: boolean;
  pipActiveOrArmed: boolean;
  remoteCastActive: boolean;
  pageDisposedOrPopped: boolean;
  holdOrError: boolean;
  hasMediaSource: boolean;
  hasSeparateAudioStream: boolean;
  wasPlaying: boolean;
}

/**
 * 视频详情页切入系统后台时的「自动后台听视频」状态转移（#617）：
 * - 用户已手动切入页内「听视频」或已激活/就绪系统画中画或正在投屏时绝不越权干预；
 * - 开启本模式后：
 *   1) bgPlay=true 且当前在播（且存在独立 DASH 音频轨或本地文件）：切至纯音频流低功耗续听（switch_audio_playing）；
 *   2) bgPlay=false 或当前已暂停（或仅单流 durl 无需重拉）：切至纯音频听视频态并遵循后台播放开关暂停/保持（suspend_audio_paused）。
 */
export function playerResolveAutoBgListenOnSystemBg(input: AutoBgListenSystemBgInput): AutoBgListenSystemBgAction {
  if (
    !input.autoBgListenOnLeave ||
    input.isLive ||
    input.alreadyAudioOnly ||
    input.autoBgListenSystemBgActive ||
    input.pipActiveOrArmed ||
    input.remoteCastActive ||
    input.pageDisposedOrPopped ||
    input.holdOrError ||
    !input.hasMediaSource
  ) {
    return 'none';
  }
  if (input.bgPlayEnabled && input.wasPlaying && input.hasSeparateAudioStream) {
    return 'switch_audio_playing';
  }
  return 'suspend_audio_paused';
}

export interface AutoBgListenFgRestoreInput {
  autoBgListenSystemBgActive: boolean;
  streamWasSwitchedToAudio: boolean;
  bgPlayEnabled: boolean;
  autoResumeOnForeground: boolean;
  wasPlayingBeforeBg: boolean;
  currentlyPlayingInBg: boolean;
  userPausedInBg: boolean;
  completedInBg: boolean;
  hasMediaSource: boolean;
}

export interface AutoBgListenFgRestoreDecision {
  shouldRestoreVideo: boolean;
  rebuildVideoStream: boolean;
  wantAutoPlay: boolean;
}

/**
 * 系统后台返回视频详情页前台时的自动切回视频决策（#617）：
 * - 仅针对因系统后台自动进入听视频态的会话恢复画面，严禁篡改用户手动开启的页内听视频；
 * - 后台期间若用户在锁屏/耳机主动暂停或已播完，恢复视频画面但保持暂停不越权起播；
 * - 若后台仍在听音频，恢复视频后无缝续播；若因关闭「后台播放」而暂停，则遵从「切回前台自动续播」开关。
 */
export function playerResolveAutoBgListenOnForeground(
  input: AutoBgListenFgRestoreInput
): AutoBgListenFgRestoreDecision {
  if (!input.autoBgListenSystemBgActive) {
    return {
      shouldRestoreVideo: false,
      rebuildVideoStream: false,
      wantAutoPlay: false
    };
  }
  const rebuildVideoStream: boolean = input.streamWasSwitchedToAudio && input.hasMediaSource;
  let wantAutoPlay: boolean = false;
  if (!input.userPausedInBg && !input.completedInBg) {
    if (input.currentlyPlayingInBg) {
      wantAutoPlay = true;
    } else if (!input.bgPlayEnabled) {
      wantAutoPlay = input.wasPlayingBeforeBg && input.autoResumeOnForeground;
    }
  }
  return {
    shouldRestoreVideo: true,
    rebuildVideoStream: rebuildVideoStream,
    wantAutoPlay: wantAutoPlay
  };
}

/**
 * 统一后台播放权限判定（区分手动「听视频」与自动后台听视频）：
 * - 手动页内听视频延续历史逻辑始终允许后台播放；
 * - 由「后台听视频模式」自动进入的纯音频态严格服从原有的「后台播放」开关（bgPlayEnabled）。
 */
export function playerShouldAllowBackgroundPlay(
  audioOnlyMode: boolean,
  autoBgListenSystemBg: boolean,
  pipActiveOrArmed: boolean,
  bgPlayEnabled: boolean
): boolean {
  const manualAudioOnly: boolean = audioOnlyMode && !autoBgListenSystemBg;
  return manualAudioOnly || pipActiveOrArmed || bgPlayEnabled;
}

export type AudioMiniBarTapAction = 'open_video' | 'open_music_sheet';

/** 迷你音频播控条点击主区域落点：来自视频详情页自动后台听视频时直返视频页恢复画面，普通听音乐保持打开全屏音乐台 */
export function resolveAudioMiniBarTapAction(videoReturnMode: boolean): AudioMiniBarTapAction {
  return videoReturnMode ? 'open_video' : 'open_music_sheet';
}

/** 迷你音频播控条副标题：在视频后台听模式下明确提示播放/暂停状态与一键返回视频 */
export function formatAudioMiniBarSubtitle(
  errorMsg: string,
  buffering: boolean,
  artist: string,
  qualityLabel: string,
  videoReturnMode: boolean,
  playing: boolean
): string {
  if (errorMsg !== '') {
    return errorMsg;
  }
  if (buffering) {
    return '正在缓冲音频...';
  }
  const safeArtist: string = artist !== '' ? artist : 'BalaBala 音频';
  if (videoReturnMode) {
    return (playing ? '听视频中 · 点此回视频' : '已暂停 · 点此回视频') + ' · ' + safeArtist;
  }
  return safeArtist + ' · ' + qualityLabel;
}

export interface PlayerAudioHandoffCardInput {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  viewCount: number;
  duration: number;
  tname: string;
  isLive: boolean;
  roomId: number;
  localFilePath: string;
  offlineQualityLabel: string;
}

/** 构造播放页移交全局「听」引擎的标准 VideoCardItem 快照（解耦大文件重复字面量） */
export function playerBuildAudioHandoffCard(input: PlayerAudioHandoffCardInput): VideoCardItem {
  const hasLocal: boolean = input.localFilePath !== '';
  return {
    id: 'pl_' + input.bvid + '_' + String(input.cid),
    bvid: input.bvid,
    aid: input.aid,
    cid: input.cid,
    title: input.title,
    cover: input.cover,
    ownerName: input.ownerName,
    ownerMid: input.ownerMid,
    ownerFace: input.ownerFace,
    viewCount: input.viewCount,
    danmakuCount: 0,
    likeCount: 0,
    duration: input.duration,
    pubdate: 0,
    tname: input.tname,
    badgeText: '',
    isLive: input.isLive,
    roomId: input.roomId,
    progressSec: 0,
    localFilePath: hasLocal ? input.localFilePath : undefined,
    preferOffline: hasLocal ? true : undefined,
    offlineQualityLabel: (hasLocal && input.offlineQualityLabel !== '') ? input.offlineQualityLabel : undefined
  };
}

/**
 * 播放页自动后台听视频会话状态机容器（零 SDK 依赖，收口系统退后台/回前台 1ms 竞态守卫，减负大宿主 `PlayerPage`）：
 * - 集中追踪 `systemBg`、`streamSwitched`、`wasPlayingBeforeBg` 与 `restoringVideo` 四态并支持一键复位；
 * - `consumeRestoreStateEvent` 屏蔽回前台切回视频流期间旧纯音频实例迟到的 `idle`/`playing` 事件，防止过早清 `isBuffering` 黑屏。
 */
export class PlayerBgListenSessionState {
  systemBg: boolean = false;
  streamSwitched: boolean = false;
  wasPlayingBeforeBg: boolean = false;
  restoringVideo: boolean = false;

  reset(): void {
    this.systemBg = false;
    this.streamSwitched = false;
    this.wasPlayingBeforeBg = false;
    this.restoringVideo = false;
  }

  /** 返回 true 表示应忽略本次过期状态事件，避免回前台切视频期间误把旧纯音频态当成首帧就绪 */
  consumeRestoreStateEvent(state: string, isPureAudioStream: boolean, playStartPending: boolean): boolean {
    if (!this.restoringVideo) {
      return false;
    }
    if (state === 'idle' || (state === 'playing' && isPureAudioStream)) {
      return true;
    }
    if (
      state === 'playing' ||
      state === 'paused' ||
      state === 'stopped' ||
      state === 'completed' ||
      state === 'error' ||
      (state === 'prepared' && !playStartPending)
    ) {
      this.restoringVideo = false;
    }
    return false;
  }
}
