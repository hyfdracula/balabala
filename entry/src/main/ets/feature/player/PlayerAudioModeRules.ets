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

export interface PlayerEntryAudioInterruptInput {
  adoptedLive: boolean;
  fromInAppPip: boolean;
  fromBgListen: boolean;
  willAutoPlay: boolean;
  hasActiveAudioSession: boolean;
}

/**
 * 判定进入视频详情页或直播间瞬间是否应暂缓打断当前全局听音频会话（#831）：
 * - 从应用内小窗/竖屏连刷无缝接管（adoptedLive）、主动由小窗/后台听播控返回（fromInAppPip / fromBgListen），
 *   或本次进入将立即自动起播（willAutoPlay=true）时，立即打断并清理旧音频防止双轨混音；
 * - 若本次进入不会自动起播（如关闭进入页自动播放、蜂窝网命中仅 Wi-Fi 自动播放、省流阅读/流量确认拦截）
 *   且全局音频引擎当前存在活跃会话，则在用户真正开始播放新内容前不打断当前音频，方便先看简介与评论。
 */
export function playerShouldDeferAudioInterruptOnEntry(
  input: PlayerEntryAudioInterruptInput
): boolean {
  if (!input.hasActiveAudioSession) {
    return false;
  }
  if (input.adoptedLive || input.fromInAppPip || input.fromBgListen || input.willAutoPlay) {
    return false;
  }
  return true;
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
  awaitingManualStart?: boolean;
  externalAudioPlaying?: boolean;
}

/**
 * 离开视频详情页返回应用内其他界面时的「自动后台听视频」仲裁（#617 / #831）：
 * - 默认关闭（autoBgListenOnLeave=false）严格维持既有退页行为；
 * - 若处于手动播放待播态（awaitingManualStart=true）或全局听引擎仍在播放其他内容（externalAudioPlaying=true）且本页未起播，
 *   直接返回 `'none'` 保留原有后台听音频且绝不弹出幽灵播控条；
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
  if ((input.awaitingManualStart === true || input.externalAudioPlaying === true) && !input.wasPlaying) {
    return 'none';
  }
  if (input.completedAtEnd && !input.wasPlaying) {
    return 'none';
  }
  return (input.bgPlayEnabled && input.wasPlaying) ? 'handoff_playing' : 'handoff_paused';
}

/** 从播放页返回关联的竖屏 Story（或反之）属于同源视频页间无缝归位，不触发离页听视频交接；显式返回首页时仍触发 */
export function playerShouldSkipAutoBgListenForReturn(
  clearToHome: boolean,
  fromSiblingVideoPage: boolean,
  switchedInPlace: boolean
): boolean {
  return !clearToHome && fromSiblingVideoPage && !switchedInPlace;
}

export interface BgListenToggleConflictResult {
  clearAutoPip: boolean;
  clearAutoSystemPip: boolean;
  toastMessage: string;
}

/**
 * 开启「后台听视频模式」时的互斥设置冲突消解（#706）：
 * - 同时关闭「返回自动小窗」（避免离页被应用内小窗抢占）与「退至后台自动开启系统画中画」（避免上滑退后台被画中画拦截无法切听视频）；
 * - 关闭「后台听视频模式」时不反向改动其他开关。
 */
export function playerResolveBgListenToggleConflicts(
  enablingBgListen: boolean,
  hadAutoPip: boolean,
  hadAutoSystemPip: boolean
): BgListenToggleConflictResult {
  if (!enablingBgListen) {
    return {
      clearAutoPip: false,
      clearAutoSystemPip: false,
      toastMessage: ''
    };
  }
  const clearAutoPip: boolean = hadAutoPip;
  const clearAutoSystemPip: boolean = hadAutoSystemPip;
  let toastMessage: string = '';
  if (clearAutoPip && clearAutoSystemPip) {
    toastMessage = '已开启后台听视频模式，并自动关闭「返回自动小窗」和「退至后台自动开启系统画中画」避免冲突';
  } else if (clearAutoPip) {
    toastMessage = '已开启后台听视频模式，并自动关闭「返回自动小窗」避免冲突';
  } else if (clearAutoSystemPip) {
    toastMessage = '已开启后台听视频模式，并自动关闭「退至后台自动开启系统画中画」避免冲突';
  }
  return {
    clearAutoPip: clearAutoPip,
    clearAutoSystemPip: clearAutoSystemPip,
    toastMessage: toastMessage
  };
}

/**
 * 系统自动画中画 900ms 兜底超时（如息屏锁屏或系统未授予自动画中画权限）时，是否应降级转入「后台听视频」续播：
 * - 当用户同时开启「退至后台自动开启系统画中画」与「后台听视频模式」且未开总「后台播放」时，
 *   若系统画中画未能实际拉起，优先自动切入纯音频后台听视频，而非直接暂停断播。
 */
export function playerShouldFallbackPipTimeoutToBgListen(
  autoBgListenOnLeave: boolean,
  pipActive: boolean,
  bgPlayEnabled: boolean,
  audioOnlyActive: boolean,
  remoteCastActive: boolean
): boolean {
  return autoBgListenOnLeave && !pipActive && !bgPlayEnabled && !audioOnlyActive && !remoteCastActive;
}

/** 为竖屏连刷（StoryPage）离开切入后台听视频构建连播听单队列（保留当前精确 bvid/cid 与上下划连刷上下文） */
export function storyBuildAudioHandoffQueue(
  items: VideoCardItem[],
  currentIndex: number,
  currentBvid: string,
  currentCid: number,
  resolvedOwnerFace: string,
  resolvedViewCount: number
): AudioHandoffQueueResult {
  const cards: VideoCardItem[] = [];
  let matchedIdx: number = -1;
  const safeCurrentBvid: string = currentBvid.trim();
  for (let i = 0; i < items.length; i++) {
    const it: VideoCardItem = items[i];
    if (it.isLive) {
      continue;
    }
    const isCur: boolean = i === currentIndex;
    const bv: string = isCur && safeCurrentBvid !== '' ? safeCurrentBvid : it.bvid.trim();
    if (bv === '') {
      continue;
    }
    const cid: number = isCur && currentCid > 0 ? currentCid : it.cid;
    const ownerFace: string = isCur && resolvedOwnerFace !== '' ? resolvedOwnerFace : it.ownerFace;
    const viewCount: number = isCur && resolvedViewCount > 0 ? resolvedViewCount : it.viewCount;
    if (isCur) {
      matchedIdx = cards.length;
    }
    cards.push({
      id: 'st_bg_' + bv + '_' + String(cid),
      bvid: bv,
      aid: it.aid,
      cid: cid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: ownerFace,
      viewCount: viewCount,
      danmakuCount: it.danmakuCount,
      likeCount: it.likeCount,
      duration: it.duration,
      pubdate: it.pubdate,
      tname: it.tname,
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0
    });
  }
  return {
    cards: cards,
    index: matchedIdx >= 0 ? matchedIdx : 0
  };
}

export type AutoBgListenSystemBgAction =
  | 'none'
  | 'switch_audio_playing'
  | 'keep_audio_playing'
  | 'suspend_audio_paused';

export type AvBgPlayPolicy = 'default' | 'bg_listen_managed' | 'bg_listen_manual' | 'strict_bg_play';

export const AV_BG_PLAY_POLICY_DEFAULT: AvBgPlayPolicy = 'default';
export const AV_BG_PLAY_POLICY_BG_LISTEN: AvBgPlayPolicy = 'bg_listen_managed';
export const AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL: AvBgPlayPolicy = 'bg_listen_manual';
export const AV_BG_PLAY_POLICY_STRICT_BG_PLAY: AvBgPlayPolicy = 'strict_bg_play';

export interface AvBgPlayDecisionInput {
  policy: AvBgPlayPolicy;
  audioOnlyActive: boolean;
  pipActive: boolean;
  autoPiPArmed: boolean;
  bgPlayEnabled: boolean;
  autoBgListenOnLeave: boolean;
  manualBgListenGranted?: boolean;
}

/**
 * 底层 AvPlayerController 统一后台播放授权仲裁（#617 / #706 / #767）：
 * - 画中画（已激活或自动就绪）与全局「后台播放」开关始终放行；
 * - `'bg_listen_managed'`（来自视频页离开移交全局播控且用户已手动点播的 AudioPlayerManager 会话、以及独立后台听托管会话）：
 *   在全局「后台播放」关闭时，由对应的「后台听」开关独立授权后台保活，不篡改总「后台播放」设置；
 * - `'bg_listen_manual'`（视频详情页、Story 竖屏连刷与直播间常规画面态及自动系统退后台听待命态，#767）：
 *   未开启对应「后台播放」时直接上滑退后台默认不自动播放（返回 false 立即优雅暂停），
 *   仅当用户在后台通过系统播控中心/锁屏/耳机主动点击「播放」（manualBgListenGranted=true）且已开启对应「后台听」模式时授权当次后台周期纯音频续听；
 * - `'strict_bg_play'`：严格仅服从画中画与全局「后台播放」开关；
 * - `'default'`（独立听音乐、手动页内听视频/听直播、应用内小窗）：保持既有逻辑（纯音频/画中画/后台播放放行）。
 */
export function playerResolveControllerCanPlayInBackground(input: AvBgPlayDecisionInput): boolean {
  if (input.pipActive || input.autoPiPArmed || input.bgPlayEnabled) {
    return true;
  }
  if (input.policy === AV_BG_PLAY_POLICY_STRICT_BG_PLAY) {
    return false;
  }
  if (input.policy === AV_BG_PLAY_POLICY_BG_LISTEN) {
    return input.autoBgListenOnLeave;
  }
  if (input.policy === AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL) {
    return input.autoBgListenOnLeave && input.manualBgListenGranted === true;
  }
  return input.audioOnlyActive;
}

/** 全局音频引擎后台策略：视频后台听返回模式受「后台听视频模式」或总「后台播放」控制，独立听音乐始终允许后台 */
export function playerResolveAudioManagerBgPlayPolicy(videoReturnMode: boolean): AvBgPlayPolicy {
  return videoReturnMode ? AV_BG_PLAY_POLICY_BG_LISTEN : AV_BG_PLAY_POLICY_DEFAULT;
}

/**
 * 视频详情页播放器后台策略（#706 / #767）：
 * - 直播间与用户手动切入的页内「听视频」走默认策略（直播间由 LiveBgListenRules 独立裁决，手动页内听视频延续历史后台续听）；
 * - 普通点播/番剧/离线视频常规画面态与自动系统退后台听视频态走 `'bg_listen_manual'`：
 *   开启总「后台播放」时退后台直切纯音频无缝续听；关闭总「后台播放」时直滑退后台先暂停待命，用户手动点击系统播控后解锁当次后台听视频。
 */
export function playerResolvePlayerPageBgPlayPolicy(
  isLive: boolean,
  audioOnlyMode: boolean,
  autoBgListenSystemBg: boolean
): AvBgPlayPolicy {
  if (isLive) {
    return AV_BG_PLAY_POLICY_DEFAULT;
  }
  if (audioOnlyMode && !autoBgListenSystemBg) {
    return AV_BG_PLAY_POLICY_DEFAULT;
  }
  return AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL;
}

/**
 * 判断应用处于系统后台且收到系统播控中心/锁屏/耳机手动「播放」指令时，
 * 是否应为当前后台周期临时授予「后台听视频/听直播」保活权限（#767）：
 * - 仅在未开对应「后台播放」、已开对应「后台听」模式且策略为 `'bg_listen_manual'` 时授权；
 * - 切回前台或进入下一后台周期时自动失效，绝不篡改全局 `bgPlay` / `liveBgPlay` 偏好。
 */
export function playerShouldGrantManualBgListenOnSessionPlay(
  appInBackground: boolean,
  policy: AvBgPlayPolicy,
  bgPlayEnabled: boolean,
  autoBgListenOnLeave: boolean
): boolean {
  return appInBackground &&
    policy === AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL &&
    !bgPlayEnabled &&
    autoBgListenOnLeave;
}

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
  /**
   * 蜂窝移动网络后台流量保护（#846）：
   * 即使未开启「后台听视频模式」，只要总「后台播放」开启且退后台前正在播放，
   * 仍自动切至纯音频流续播，避免熄屏/后台持续拉取 1080P/4K 视频轨耗尽流量；
   * 回到前台后由既有 restore 流程自动恢复视频画面。Wi-Fi 下保持原有行为不变。
   */
  cellularBackgroundAudioSwitch?: boolean;
  awaitingManualStart?: boolean;
  externalAudioPlaying?: boolean;
}

/**
 * 视频详情页与竖屏连刷直接上滑切入系统后台时的「自动后台听视频」状态转移（#617 / #706 / #767 / #831）：
 * - 用户已手动切入页内「听视频」、已激活/就绪系统画中画、正在投屏或处于直播/阻断/报错态时绝不越权干预；
 * - 本页处于手动待播态（awaitingManualStart=true）或全局听音频仍在播放其他内容（externalAudioPlaying=true）且本页未起播时，
 *   返回 `'none'` 避免误接管系统后台待命态与释放当前听音频后台任务；
 * - 与离页返回应用内（playerResolveAutoBgListenOnLeave）保持完全一致的播放逻辑：
 *   1) 已开启「后台播放」（bgPlayEnabled=true）且退后台前正在播放：
 *      仅蜂窝网络且有独立在线音轨时切纯音频省流，其余场景复用原流，避免前后台双向重载；
 *   2) 未开启「后台播放」（bgPlayEnabled=false）或退后台前已暂停（wasPlaying=false）：
 *      切入听视频暂停待命态（suspend_audio_paused），绝不自动后台播放，由用户在系统播控中心/锁屏/耳机手动控制播放。
 */
export function playerResolveAutoBgListenOnSystemBg(input: AutoBgListenSystemBgInput): AutoBgListenSystemBgAction {
  if (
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
  if ((input.awaitingManualStart === true || input.externalAudioPlaying === true) && !input.wasPlaying) {
    return 'none';
  }
  const cellularTrafficGuard: boolean = input.cellularBackgroundAudioSwitch === true && input.bgPlayEnabled;
  if (!input.autoBgListenOnLeave && !cellularTrafficGuard) {
    return 'none';
  }
  if (input.bgPlayEnabled && input.wasPlaying) {
    if (cellularTrafficGuard && input.hasSeparateAudioStream) {
      return 'switch_audio_playing';
    }
    // 蜂窝流量保护未开启独立听视频模式时，无独立音轨也不强行进入听视频态，保持旧行为
    return input.autoBgListenOnLeave ? 'keep_audio_playing' : 'none';
  }
  if (!input.autoBgListenOnLeave) {
    return 'none';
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
  bgInterruptedByAudioFocus?: boolean;
}

export interface AutoBgListenFgRestoreDecision {
  shouldRestoreVideo: boolean;
  rebuildVideoStream: boolean;
  wantAutoPlay: boolean;
}

/**
 * 系统后台返回视频详情页前台时的自动切回视频决策（#617 / #706）：
 * - 仅针对因系统后台自动进入听视频态的会话恢复画面，严禁篡改用户手动开启的页内听视频；
 * - 后台期间若用户在锁屏/耳机主动暂停、被其他音频焦点打断或已播完，恢复视频画面但保持暂停不越权起播；
 * - 若后台仍在听音频（含切音频流起播在途快速切回前台），恢复视频后无缝续播；否则遵从「切回前台自动续播」开关。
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
  if (!input.userPausedInBg && !input.completedInBg && input.bgInterruptedByAudioFocus !== true) {
    if (input.currentlyPlayingInBg) {
      wantAutoPlay = true;
    } else if (!input.bgPlayEnabled || input.streamWasSwitchedToAudio) {
      // 含后台切纯音频流起播在途/未及时上报 playing 时快速切回前台：仍按退后台前播放态与前台续播开关恢复播放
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
 * 统一后台播放权限判定（区分手动「听视频」与自动后台听视频，#617 / #706 / #767）：
 * - 手动页内听视频延续历史逻辑始终允许后台播放；
 * - 由「后台听视频模式」自动进入系统后台的听视频态，未开总「后台播放」时默认暂停不自动播放，
 *   仅在总「后台播放」开启或用户在后台手动点击系统播控触发当次听视频（manualBgListenGranted=true）时放行。
 */
export function playerShouldAllowBackgroundPlay(
  audioOnlyMode: boolean,
  autoBgListenSystemBg: boolean,
  pipActiveOrArmed: boolean,
  bgPlayEnabled: boolean,
  autoBgListenOnLeave: boolean = false,
  manualBgListenGranted: boolean = false
): boolean {
  const manualAudioOnly: boolean = audioOnlyMode && !autoBgListenSystemBg;
  const bgListenAllowed: boolean = autoBgListenSystemBg && autoBgListenOnLeave && manualBgListenGranted;
  return manualAudioOnly || bgListenAllowed || pipActiveOrArmed || bgPlayEnabled;
}

/** 格式化设置页「后台听视频模式」副标题（随「后台播放」与「退至后台自动开启系统画中画」实时说明精确行为，#767） */
export function formatVodBgListenSettingsSubtitle(
  bgPlay: boolean,
  autoSystemPipOnBackground: boolean
): string {
  if (autoSystemPipOnBackground) {
    return bgPlay
      ? '离开视频页返回应用内自动拉起播控续听；上滑退后台优先系统画中画，息屏或画中画未拉起时自动切入听视频续播'
      : '离开视频页返回应用内拉起播控并暂停挂起；上滑退后台优先系统画中画，息屏或画中画未拉起时默认暂停，可在系统播控手动点播听视频';
  }
  if (bgPlay) {
    return '离开视频页返回应用内时自动切为纯音频并拉起播控续听，直接上滑退至系统后台也会自动切入听视频持续播放；再切回前台或点播控即恢复视频';
  }
  return '离开视频页返回应用内时拉起播控并暂停挂起，直接上滑退至系统后台同样默认暂停不自动播放；在播控条或系统播控中心手动点播放后可后台听视频，切回前台自动恢复视频';
}

export type AudioMiniBarTapAction = 'open_video' | 'open_music_sheet';

/** 迷你音频播控条点击主区域落点：来自视频详情页自动后台听视频时直返视频页恢复画面，普通听音乐保持打开全屏音乐台 */
export function resolveAudioMiniBarTapAction(videoReturnMode: boolean): AudioMiniBarTapAction {
  return videoReturnMode ? 'open_video' : 'open_music_sheet';
}

/** 迷你音频播控条副标题：在视频/直播后台听模式下明确提示播放/暂停状态与一键返回画面 */
export function formatAudioMiniBarSubtitle(
  errorMsg: string,
  buffering: boolean,
  artist: string,
  qualityLabel: string,
  videoReturnMode: boolean,
  playing: boolean,
  isLive: boolean = false
): string {
  if (errorMsg !== '') {
    return errorMsg;
  }
  if (buffering) {
    return '正在缓冲音频...';
  }
  const safeArtist: string = artist !== '' ? artist : 'BalaBala 音频';
  if (videoReturnMode) {
    if (isLive) {
      return (playing ? '听直播中 · 点此回直播' : '已暂停 · 点此回直播') + ' · ' + safeArtist;
    }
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

  private switchTimer: number = -1;

  // 短暂离开时保持视频会话。持续使用蜂窝网络才切换到独立音轨。
  deferCellularSwitch(run: () => void): void {
    if (!this.systemBg || this.streamSwitched || this.switchTimer !== -1) {
      return;
    }
    const timer: number = setTimeout(() => {
      if (this.switchTimer !== timer) { return; }
      this.switchTimer = -1;
      if (this.systemBg && !this.streamSwitched) {
        run();
      }
    }, 5000);
    this.switchTimer = timer;
  }

  reset(): void {
    if (this.switchTimer !== -1) {
      clearTimeout(this.switchTimer);
      this.switchTimer = -1;
    }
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
