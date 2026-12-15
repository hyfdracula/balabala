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
