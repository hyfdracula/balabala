import { HeroTransition } from './HeroTransition';
import { PageTransitionEngine } from './PageTransitionEngine';
import { PlayerRouteParam, StoryRouteParam, VideoCardItem, WhisperChatRouteParam } from './Types';
import { NetUtil } from '../core/net/NetUtil';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import {
  playerResolveInitialAudioOnlyMode,
  playerShouldAllowAutoStoryWithAudioOnly
} from '../feature/player/PlayerAudioModeRules';

let nextRouteTokenSeq: number = 0;

/** 为每次播放页 / Story 路由分配全局递增唯一令牌，彻底区分新入栈与子页回退 */
export function allocateRouteToken(): number {
  nextRouteTokenSeq += 1;
  return nextRouteTokenSeq;
}

/** 构造播放页路由内容签名（用于在极端系统复用场景下识别目标媒体变更） */
export function playerRouteSignature(p: PlayerRouteParam | null | undefined): string {
  if (p === null || p === undefined) {
    return '';
  }
  const bv: string = p.bvid !== undefined ? p.bvid : '';
  const aid: number = p.aid !== undefined && Number.isFinite(p.aid) ? Math.floor(p.aid) : 0;
  const cid: number = p.cid !== undefined && Number.isFinite(p.cid) ? Math.floor(p.cid) : 0;
  const live: number = p.isLive === true ? 1 : 0;
  const rid: number = p.roomId !== undefined && Number.isFinite(p.roomId) ? Math.floor(p.roomId) : 0;
  const bgm: number = p.isBangumi === true ? 1 : 0;
  const sid: number = p.seasonId !== undefined && Number.isFinite(p.seasonId) ? Math.floor(p.seasonId) : 0;
  const ep: number = p.epId !== undefined && Number.isFinite(p.epId) ? Math.floor(p.epId) : 0;
  const page: number = p.pageIndex !== undefined && Number.isFinite(p.pageIndex) ? Math.floor(p.pageIndex) : 0;
  const start: number = p.startMs !== undefined && Number.isFinite(p.startMs) ? Math.floor(p.startMs) : 0;
  const tab: string = p.initialTab !== undefined ? p.initialTab : '';
  return bv + '|' + aid + '|' + cid + '|' + live + '|' + rid + '|' + bgm + '|' + sid + '|' + ep + '|' + page + '|' + start + '|' + tab;
}

function shouldRedirectPlayerParamToStory(param: PlayerRouteParam): boolean {
  const cfg: AppSettings = PrefsStore.settings();
  if (!cfg.storyAutoAllVideos) {
    return false;
  }
  if (param.forcePlayerPage === true || param.forceVideoMode === true) {
    return false;
  }
  if (param.playlist !== undefined && param.playlist.length > 0) {
    return false;
  }
  if (param.isLive === true || (param.roomId !== undefined && param.roomId > 0)) {
    return false;
  }
  const willStartAudioOnly: boolean = playerResolveInitialAudioOnlyMode(
    false,
    false,
    cfg.rememberAudioOnlyMode,
    PrefsStore.loadRememberedAudioOnlyMode()
  );
  if (!playerShouldAllowAutoStoryWithAudioOnly(willStartAudioOnly)) {
    return false;
  }
  if (
    param.isBangumi === true ||
    (param.seasonId !== undefined && param.seasonId > 0) ||
    (param.epId !== undefined && param.epId > 0)
  ) {
    return false;
  }
  if (param.commentJump !== undefined) {
    return false;
  }
  if (param.initialTab !== undefined && param.initialTab !== '' && param.initialTab !== 'intro') {
    return false;
  }
  if (param.pageIndex !== undefined && param.pageIndex > 0) {
    return false;
  }
  if (param.bvid === '' && param.aid <= 0) {
    return false;
  }
  if (NetUtil.isCellular() && (cfg.dataSaverReadMode || cfg.cellularWarn || cfg.autoPlayWifiOnly)) {
    return false;
  }
  return true;
}

function buildStoryCardFromPlayerParam(param: PlayerRouteParam): VideoCardItem {
  const cardId: string = param.bvid !== '' ? ('story_' + param.bvid) : ('story_av' + String(param.aid));
  const progSec: number = (param.startMs !== undefined && param.startMs > 0) ? Math.floor(param.startMs / 1000) : 0;
  return {
    id: cardId,
    bvid: param.bvid,
    aid: param.aid,
    cid: param.cid,
    title: param.title,
    cover: param.cover,
    ownerName: param.ownerName,
    ownerMid: param.ownerMid,
    ownerFace: param.ownerFace,
    viewCount: param.viewCount ?? 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: param.duration,
    pubdate: 0,
    tname: '',
    badgeText: '',
    isLive: false,
    roomId: 0,
    progressSec: progSec,
    width: param.videoWidth,
    height: param.videoHeight,
    argueMsg: param.argueMsg,
    argueLink: param.argueLink,
    isChargeOnly: param.isChargeOnly
  };
}

export function buildStoryRouteParamFromPlayerParam(param: PlayerRouteParam): StoryRouteParam {
  const resumeMs: number | undefined =
    (param.startMs !== undefined && Number.isFinite(param.startMs) && param.startMs >= 1000)
      ? Math.floor(param.startMs)
      : undefined;
  return {
    initialItems: [buildStoryCardFromPlayerParam(param)],
    startIndex: 0,
    initialResumeMs: resumeMs
  };
}

/**
 * 强制以 LaunchMode.NEW_INSTANCE 压入播放页：
 * - 若上一次退场自定义转场仍在途，先温和收敛避免新旧转场叠帧触发系统复用或丢回调；
 * - 规避鸿蒙 Navigation 在默认 STANDARD 模式下复用刚退栈/缓存的同名 'player' NavDestination，
 *   杜绝退出视频后点击下一个视频仍进入上一个视频的问题；
 * - 当用户开启「所有视频默认进 Story 连刷（不限比例）」时，普通视频自动直达 Story 竖屏连刷页并透传续播进度。
 */
export function pushFreshPlayerRoute(stack: NavPathStack, param: PlayerRouteParam, animated: boolean = true): void {
  if (HeroTransition.isPopInFlight()) {
    HeroTransition.flushActiveNavTransition();
  }
  if (PageTransitionEngine.isTransitionInFlight()) {
    PageTransitionEngine.flushActiveTransition();
  }
  if (shouldRedirectPlayerParamToStory(param)) {
    HeroTransition.clearPendingStorySource();
    const sp: StoryRouteParam = buildStoryRouteParamFromPlayerParam(param);
    pushFreshStoryRoute(stack, sp, animated);
    return;
  }
  param.routeToken = allocateRouteToken();
  if (param.isLive === true && (param.roomId ?? 0) > 0 && param.fromInAppPip !== true) {
    PlayPreloadCache.warmLive(Math.floor(param.roomId!));
  }
  const info: NavPathInfo = new NavPathInfo('player', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.pushPath(info, opts);
}

/** 强制以 LaunchMode.NEW_INSTANCE 压入 Story 竖屏连刷页 */
export function pushFreshStoryRoute(stack: NavPathStack, param: StoryRouteParam, animated: boolean = true): void {
  if (HeroTransition.isPopInFlight()) {
    HeroTransition.flushActiveNavTransition();
  }
  if (PageTransitionEngine.isTransitionInFlight()) {
    PageTransitionEngine.flushActiveTransition();
  }
  param.routeToken = allocateRouteToken();
  const info: NavPathInfo = new NavPathInfo('story', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.pushPath(info, opts);
}

/** 强制以 LaunchMode.NEW_INSTANCE 压入私信聊天页，避免多入口连续发起不同用户私信时复用旧实例状态 */
export function pushFreshWhisperChatRoute(
  stack: NavPathStack,
  param: WhisperChatRouteParam,
  animated: boolean = true
): void {
  if (HeroTransition.isPopInFlight()) {
    HeroTransition.flushActiveNavTransition();
  }
  if (PageTransitionEngine.isTransitionInFlight()) {
    PageTransitionEngine.flushActiveTransition();
  }
  const info: NavPathInfo = new NavPathInfo('whisper_chat', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.pushPath(info, opts);
}

/** 强制以 LaunchMode.NEW_INSTANCE 替换栈顶为 Story 竖屏连刷页 */
export function replaceFreshStoryRoute(stack: NavPathStack, param: StoryRouteParam, animated: boolean = true): void {
  HeroTransition.clearPendingPlayerSource();
  HeroTransition.clearPendingStorySource();
  param.routeToken = allocateRouteToken();
  const info: NavPathInfo = new NavPathInfo('story', param);
  const opts: NavigationOptions = {
    launchMode: LaunchMode.NEW_INSTANCE,
    animated: animated
  };
  stack.replacePath(info, opts);
}
