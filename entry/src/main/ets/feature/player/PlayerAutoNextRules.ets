import { VideoCardItem, VideoPagePart, VideoSeasonEpisode } from '../../common/Types';

/**
 * PlayerAutoNextRules: 点播播放页自然播完后的自动连播仲裁纯规则引擎。
 *
 * 根因治理：
 * 1. 评论阅读防打断：覆盖直板单栏评论页签、视频折叠看评论、折叠屏/平板底部双栏滚动或近期操作评论、
 *    全屏分屏评论抽屉、楼中楼/对话半模态、发评论/笔记/选词/大图预览全部形态，播完暂缓自动切视频，
 *    保留完整评论列表、滚动位置与输入草稿；
 * 2. 非合集单视频相关推荐播完可取消倒计时：消除“0ms 说即将、实秒切”的无征兆强切，提供倒计时预告、
 *    取消、立即播放与一键关闭自动连播推荐；
 * 3. 多分 P / 合集 / 番剧 / 外部队列在非评论态维持顺滑自动连播；后台或画中画内不弹前台倒计时。
 *
 * 纯 ArkTS 零 HarmonyOS SDK 依赖，便于 Node 回归测试直接覆盖全部状态转移与边界。
 */

export type PlayerAutoNextTargetKind = 'playlist' | 'part' | 'season' | 'related';
export type PlayerCompleteAutoNextAction = 'none' | 'immediate' | 'countdown' | 'defer_comments';
export type PlayerAutoNextBannerMode = 'countdown' | 'deferred';
export type PlayLoopMode = 'pause' | 'single' | 'list' | 'list_loop' | 'reverse' | 'random';

export const PLAY_LOOP_MODE_PAUSE: PlayLoopMode = 'pause';
export const PLAY_LOOP_MODE_SINGLE: PlayLoopMode = 'single';
export const PLAY_LOOP_MODE_LIST: PlayLoopMode = 'list';
export const PLAY_LOOP_MODE_LIST_LOOP: PlayLoopMode = 'list_loop';
export const PLAY_LOOP_MODE_REVERSE: PlayLoopMode = 'reverse';
export const PLAY_LOOP_MODE_RANDOM: PlayLoopMode = 'random';

export const PLAY_LOOP_MODES_ALL: PlayLoopMode[] = [
  PLAY_LOOP_MODE_PAUSE,
  PLAY_LOOP_MODE_SINGLE,
  PLAY_LOOP_MODE_LIST,
  PLAY_LOOP_MODE_LIST_LOOP,
  PLAY_LOOP_MODE_REVERSE,
  PLAY_LOOP_MODE_RANDOM
];

/** 归一化点播播完循环模式，未知或历史非法值安全回退为默认顺序播放（'list'） */
export function normalizePlayLoopMode(raw: string | undefined | null): PlayLoopMode {
  if (raw === PLAY_LOOP_MODE_PAUSE ||
    raw === PLAY_LOOP_MODE_SINGLE ||
    raw === PLAY_LOOP_MODE_LIST ||
    raw === PLAY_LOOP_MODE_LIST_LOOP ||
    raw === PLAY_LOOP_MODE_REVERSE ||
    raw === PLAY_LOOP_MODE_RANDOM) {
    return raw;
  }
  return PLAY_LOOP_MODE_LIST;
}

/** 仅列表循环（'list_loop'）在播完最后一集或手动/外设首尾切集时回绕至首/尾集；顺序播放（'list'）到末尾即止 */
export function shouldWrapLoopNavigation(playLoopMode: string | undefined | null): boolean {
  return normalizePlayLoopMode(playLoopMode) === PLAY_LOOP_MODE_LIST_LOOP;
}

/** 面向播放工具箱与设置页的一句话模式释义，清晰区分「顺序播放（播完即止）」与「列表循环（首尾循环）」 */
export function playLoopModeHintText(playLoopMode: string | undefined | null): string {
  const mode: PlayLoopMode = normalizePlayLoopMode(playLoopMode);
  if (mode === PLAY_LOOP_MODE_PAUSE) {
    return '播完暂停：当前视频结束后停止播放';
  }
  if (mode === PLAY_LOOP_MODE_SINGLE) {
    return '单集循环：重复循环播放当前视频';
  }
  if (mode === PLAY_LOOP_MODE_LIST_LOOP) {
    return '列表循环：播完当前分 P / 合集 / 列表最后一集后回到第 1 集循环';
  }
  if (mode === PLAY_LOOP_MODE_REVERSE) {
    return '倒序连播：按倒序依次播放上一集，播完第 1 集后自动暂停';
  }
  if (mode === PLAY_LOOP_MODE_RANDOM) {
    return '随机连播：在当前分 P / 合集 / 列表中随机切换下一集';
  }
  return '顺序播放：播完当前分 P / 合集 / 列表最后一集后自动暂停，不循环也不跳出推荐';
}

/** 顺序播放 / 倒序连播到达结构化选集（列表 / 分 P / 合集 / 番剧）首尾边界自然停播时的前台轻提示 */
export function resolveListBoundaryStopToast(
  playLoopMode: string | undefined | null,
  hasPlaylist: boolean,
  hasParts: boolean,
  hasSeason: boolean,
  isBangumi: boolean
): string {
  const mode: PlayLoopMode = normalizePlayLoopMode(playLoopMode);
  if (mode !== PLAY_LOOP_MODE_LIST && mode !== PLAY_LOOP_MODE_REVERSE) {
    return '';
  }
  const isRev: boolean = mode === PLAY_LOOP_MODE_REVERSE;
  if (hasPlaylist) {
    return isRev ? '已播完播放列表第 1 项，已自动暂停' : '播放列表已播完，已自动暂停';
  }
  if (hasParts && (isBangumi || !hasSeason)) {
    if (isBangumi) {
      return isRev ? '已播完第 1 集，已自动暂停' : '已播完最后一集，已自动暂停';
    }
    return isRev ? '已播完 P1，已自动暂停' : '分 P 已全部播完，已自动暂停';
  }
  if (hasSeason) {
    if (isBangumi) {
      return isRev ? '已播完第 1 集，已自动暂停' : '已播完最后一集，已自动暂停';
    }
    return isRev ? '已播完合集第 1 集，已自动暂停' : '合集已播完，已自动暂停';
  }
  return '';
}

export interface PlayerAutoNextCandidate {
  kind: PlayerAutoNextTargetKind;
  title: string;
  isRandom: boolean;
  playlistNextIdx: number;
  videoItem: VideoCardItem | null;
  part: VideoPagePart | null;
  seasonEp: VideoSeasonEpisode | null;
}

export interface PlayerAutoNextBannerState {
  mode: PlayerAutoNextBannerMode;
  targetKind: PlayerAutoNextTargetKind;
  nextTitle: string;
  remainSec: number;
  isRandom: boolean;
}

export function createAutoNextBannerState(
  mode: PlayerAutoNextBannerMode,
  targetKind: PlayerAutoNextTargetKind,
  nextTitle: string,
  remainSec: number,
  isRandom: boolean
): PlayerAutoNextBannerState {
  return {
    mode: mode,
    targetKind: targetKind,
    nextTitle: nextTitle,
    remainSec: remainSec,
    isRandom: isRandom
  };
}

export const PLAYER_AUTO_NEXT_COUNTDOWN_SEC: number = 5;
export const PLAYER_COMMENT_INTERACT_HOLD_MS: number = 25000;
export const PLAYER_COMMENT_SCROLL_THRESHOLD_VP: number = 24;

export interface PlayerCommentReadingContext {
  isFullscreen: boolean;
  isBottomDualColumn: boolean;
  activeTab: string;
  dualRightTab: string;
  videoCollapsed: boolean;
  commentListScrolledFromTop: number;
  lastCommentInteractAtMs: number;
  nowMs: number;
  fsCommentDrawerOpen: boolean;
  subSheetOpen: boolean;
  subDialogOpen: boolean;
  commentComposeOpen: boolean;
  commentTextSelecting: boolean;
  noteSheetOpen: boolean;
  bigImgOpen: boolean;
}

export interface PlayerCompleteAutoNextInput {
  playLoopMode: string;
  autoPlayNext: boolean;
  pauseAutoNextOnComments: boolean;
  isPortraitFullscreen?: boolean;
  portraitFsNoAutoNextRelated?: boolean;
  inBackgroundOrPip: boolean;
  isReadingComments: boolean;
  hasCandidate: boolean;
  candidateKind: PlayerAutoNextTargetKind | '';
  isRandomRelated: boolean;
  /**
   * 应用退后台且当前并非纯音频/后台听续播态（无画中画可见画面）：
   * 禁止自动连播下一条视频，避免熄屏后无限连播视频轨产生夜间流量（#846）。
   */
  backgroundVideoNoAudioListen?: boolean;
}

/**
 * 判定当前点播场景是否允许自动连播非合集相关推荐视频：
 * - 全局关闭 autoPlayNext 时直接禁止；
 * - 处于竖屏全屏且开启「竖屏全屏播完不自动连播推荐」时仅阻断 related 推荐视频，
 *   不影响横屏全屏/半屏推荐连播，也不影响分 P / 合集 / 番剧 / 播放队列与单集循环。
 */
export function resolvePlayerAllowRelatedAutoNext(
  autoPlayNext: boolean,
  isPortraitFullscreen: boolean,
  portraitFsNoAutoNextRelated: boolean
): boolean {
  if (!autoPlayNext) {
    return false;
  }
  if (isPortraitFullscreen && portraitFsNoAutoNextRelated) {
    return false;
  }
  return true;
}

export interface PlayerCompleteAutoNextDecision {
  action: PlayerCompleteAutoNextAction;
  countdownSec: number;
  toastText: string;
}

/**
 * 精准判定用户当前是否正在阅读或操作评论区（跨直板竖屏 / 折叠屏双栏 / 平板宽屏 / 全屏抽屉全形态）：
 * - 任何形态下打开楼中楼、对话、写评论、写笔记、评论选词、查看大图预览均判为阅读交互中；
 * - 全屏态仅在全屏右侧评论抽屉打开时判为阅读评论中；
 * - 底部双栏形态（平板/折叠展开）右侧常驻评论栏，仅在右栏切在 comments 且已折叠视频、列表已离开顶部、
 *   或近期存在评论区触摸/滚动/点击交互时才判为阅读评论中，避免大屏纯看视频被误判而永久不连播；
 * - 竖屏单栏与宽屏单栏（右侧默认简介）在切至 comments 页签或折叠视频看评论时判为阅读评论中。
 */
export function isPlayerActivelyReadingComments(ctx: PlayerCommentReadingContext): boolean {
  if (ctx.subSheetOpen ||
    ctx.subDialogOpen ||
    ctx.commentComposeOpen ||
    ctx.commentTextSelecting ||
    ctx.noteSheetOpen ||
    ctx.bigImgOpen) {
    return true;
  }
  if (ctx.isFullscreen) {
    return ctx.fsCommentDrawerOpen;
  }
  if (ctx.videoCollapsed) {
    return true;
  }
  if (ctx.isBottomDualColumn) {
    if (ctx.dualRightTab !== 'comments') {
      return false;
    }
    const scrolled: number = Number.isFinite(ctx.commentListScrolledFromTop)
      ? ctx.commentListScrolledFromTop
      : 0;
    if (scrolled > PLAYER_COMMENT_SCROLL_THRESHOLD_VP) {
      return true;
    }
    if (ctx.lastCommentInteractAtMs > 0) {
      const elapsed: number = ctx.nowMs - ctx.lastCommentInteractAtMs;
      if (elapsed >= 0 && elapsed <= PLAYER_COMMENT_INTERACT_HOLD_MS) {
        return true;
      }
    }
    return false;
  }
  return ctx.activeTab === 'comments';
}

/**
 * 自然播完时的自动连播状态机决策：
 * - playLoopMode 为 pause / single 或无候选目标时停止（'none'）；
 * - 非合集相关推荐（candidateKind === 'related'）受 autoPlayNext 开关控制；
 * - 前台且开启 pauseAutoNextOnComments 并正在阅读评论时一律暂缓连播（'defer_comments'）；
 * - 后台或画中画中直接无缝连播（'immediate'）；
 * - 前台非合集相关推荐进入 5 秒可取消倒计时预告（'countdown'）；
 * - 前台分 P / 合集 / 番剧 / 播放队列保持流畅连播（'immediate'）。
 */
export function resolvePlayerCompleteAutoNext(
  input: PlayerCompleteAutoNextInput
): PlayerCompleteAutoNextDecision {
  if (input.playLoopMode === 'pause' || input.playLoopMode === 'single') {
    return { action: 'none', countdownSec: 0, toastText: '' };
  }
  if (!input.hasCandidate || input.candidateKind === '') {
    return { action: 'none', countdownSec: 0, toastText: '' };
  }
  if (input.candidateKind === 'related' && !resolvePlayerAllowRelatedAutoNext(
    input.autoPlayNext,
    input.isPortraitFullscreen === true,
    input.portraitFsNoAutoNextRelated === true
  )) {
    return { action: 'none', countdownSec: 0, toastText: '' };
  }
  if (input.backgroundVideoNoAudioListen === true) {
    return { action: 'none', countdownSec: 0, toastText: '' };
  }
  if (!input.inBackgroundOrPip && input.pauseAutoNextOnComments && input.isReadingComments) {
    return {
      action: 'defer_comments',
      countdownSec: 0,
      toastText: '阅读评论中，已暂缓自动连播'
    };
  }
  if (input.inBackgroundOrPip) {
    return {
      action: 'immediate',
      countdownSec: 0,
      toastText: input.candidateKind === 'related'
        ? (input.isRandomRelated ? '随机连播推荐视频' : '自动连播下一个视频')
        : ''
    };
  }
  if (input.candidateKind === 'related') {
    return {
      action: 'countdown',
      countdownSec: PLAYER_AUTO_NEXT_COUNTDOWN_SEC,
      toastText: ''
    };
  }
  return {
    action: 'immediate',
    countdownSec: 0,
    toastText: ''
  };
}

/** 倒计时期间用户切换到评论或 AI 总结页签时自动取消倒计时，避免正在切换阅读时被切走。 */
export function shouldCancelAutoNextCountdownOnTabSwitch(nextTab: string): boolean {
  return nextTab === 'comments' || nextTab === 'ai';
}

/** 判定舞台中央自动连播浮卡是否应被抑制（锁屏/折叠/报错/播放中/缓冲/省流拦停态不展示）。 */
export function shouldSuppressAutoNextOverlay(
  screenLocked: boolean,
  videoCollapsed: boolean,
  playError: string,
  isPlaying: boolean,
  isBuffering: boolean,
  dataSaverHold: boolean,
  cellularConfirmHold: boolean
): boolean {
  return screenLocked || videoCollapsed || playError !== '' || isPlaying || isBuffering ||
    dataSaverHold || cellularConfirmHold;
}

/** 按视频舞台实际宽度计算紧凑居中卡片宽度，确保竖屏小窗、宽屏分栏与横屏全屏均不溢出也不遮挡边角按钮。 */
export function resolveAutoNextCardWidthVp(stageW: number): number {
  const safeW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 360;
  const avail: number = Math.round(safeW - 32);
  if (avail < 220) {
    return Math.max(188, avail);
  }
  return Math.min(336, avail);
}

/**
 * 计算舞台中央自动连播浮卡的纵向避让偏移（vp）：
 * - 竖屏小窗控条可见时，底部双行控条与高能曲线区高于顶栏，向上微移使卡片居于顶/底控条净空正中，避免压住进度条；
 * - 全屏、宽屏大舞台或控条隐藏时保持几何正中（0）。
 */
export function resolveAutoNextCardOffsetY(
  stageH: number,
  isFullscreen: boolean,
  controlsVisible: boolean,
  twoRowBottomBar: boolean,
  hasHighEnergyBar: boolean
): number {
  if (!controlsVisible || isFullscreen) {
    return 0;
  }
  const safeH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 220;
  if (safeH >= 320) {
    return 0;
  }
  if (twoRowBottomBar && hasHighEnergyBar) {
    return -24;
  }
  if (twoRowBottomBar || hasHighEnergyBar) {
    return -16;
  }
  return -10;
}

export function formatAutoNextHeadline(
  mode: PlayerAutoNextBannerMode,
  remainSec: number,
  kind: PlayerAutoNextTargetKind,
  isRandom: boolean
): string {
  if (mode === 'deferred') {
    return '阅读评论中 · 已暂缓连播';
  }
  const sec: number = Math.max(1, Math.floor(remainSec));
  if (kind === 'related') {
    return String(sec) + ' 秒后' + (isRandom ? '随机连播推荐视频' : '自动播放下一个');
  }
  if (kind === 'playlist') {
    return String(sec) + ' 秒后播放列表下一项';
  }
  return String(sec) + ' 秒后播放下一集';
}

export function formatAutoNextActionLabel(
  mode: PlayerAutoNextBannerMode,
  kind: PlayerAutoNextTargetKind
): string {
  if (mode === 'countdown') {
    return '立即播放';
  }
  if (kind === 'part' || kind === 'season') {
    return '播放下一集';
  }
  if (kind === 'playlist') {
    return '播放下一项';
  }
  return '播放下一个';
}

export interface PlayerAutoNextSlotInput {
  mode: string;
  allowRelated: boolean;
  playlistCount: number;
  playlistIdx: number;
  partCount: number;
  currentPartIdx: number;
  isBangumi: boolean;
  bangumiSeasonEpCount: number;
  seasonCount: number;
  currentSeasonIdx: number;
  relatedCount: number;
  randomUnit?: number;
}

export interface PlayerAutoNextSlotResult {
  kind: PlayerAutoNextTargetKind | '';
  index: number;
  isRandom: boolean;
  useBangumiSeasonEp: boolean;
}

function pickSlotIndex(cur: number, len: number, mode: string, randomUnit?: number): number {
  if (len <= 1 || cur < 0 || cur >= len) {
    return -1;
  }
  const norm: PlayLoopMode = normalizePlayLoopMode(mode);
  if (norm === PLAY_LOOP_MODE_RANDOM) {
    const unit: number = (randomUnit !== undefined && Number.isFinite(randomUnit))
      ? Math.max(0, Math.min(0.999999, randomUnit))
      : Math.random();
    let r: number = Math.floor(unit * len);
    if (r === cur) {
      r = (cur + 1) % len;
    }
    return r;
  }
  if (norm === PLAY_LOOP_MODE_LIST_LOOP) {
    return (cur + 1) % len;
  }
  const step: number = norm === PLAY_LOOP_MODE_REVERSE ? -1 : 1;
  const next: number = cur + step;
  return next >= 0 && next < len ? next : -1;
}

/**
 * 统一 4 级优先级的连播目标槽位选择器（外部队列 -> 分 P / 番剧分集 -> 合集/系列 -> 非合集单视频相关推荐）：
 * - 严格尊重结构化选集边界：处于活跃外部队列 / 多分 P / 合集 / 番剧时：
 *   - `list`（顺序播放）与 `reverse`（倒序连播）播到末尾/首集后直接停播，绝不回绕循环，也不越界穿透至无关相关推荐；
 *   - `list_loop`（列表循环）播到最后一集后自动回绕至第 1 集循环播放，绝不跳出当前合集/分 P/列表；
 *   - 普通多 P 视频若同时隶属多集合集，P 末顺延进入所属合集下一集（`list_loop` 在合集末回绕第 1 集）；
 * - 仅非合集 / 非分 P / 非外部队列的普通单视频才受 `allowRelated`（自动连播推荐）控制。
 */
export function pickPlayerAutoNextSlot(input: PlayerAutoNextSlotInput): PlayerAutoNextSlotResult {
  const norm: PlayLoopMode = normalizePlayLoopMode(input.mode);
  if (norm === PLAY_LOOP_MODE_PAUSE || norm === PLAY_LOOP_MODE_SINGLE) {
    return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
  }
  const isRand: boolean = norm === PLAY_LOOP_MODE_RANDOM;
  const isListLoop: boolean = norm === PLAY_LOOP_MODE_LIST_LOOP;
  const hasPlaylist: boolean = input.playlistCount > 1 && input.playlistIdx >= 0 && input.playlistIdx < input.playlistCount;
  const hasParts: boolean = input.partCount > 1 && input.currentPartIdx >= 0 && input.currentPartIdx < input.partCount;
  const hasSeason: boolean = input.seasonCount > 1 && input.currentSeasonIdx >= 0 && input.currentSeasonIdx < input.seasonCount;

  if (hasPlaylist) {
    const nextIdx: number = pickSlotIndex(input.playlistIdx, input.playlistCount, norm, input.randomUnit);
    if (nextIdx >= 0) {
      return { kind: 'playlist', index: nextIdx, isRandom: isRand, useBangumiSeasonEp: false };
    }
    return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
  }
  if (hasParts) {
    if (!input.isBangumi && hasSeason && isListLoop) {
      if (input.currentPartIdx + 1 < input.partCount) {
        return { kind: 'part', index: input.currentPartIdx + 1, isRandom: false, useBangumiSeasonEp: false };
      }
      return {
        kind: 'season',
        index: (input.currentSeasonIdx + 1) % input.seasonCount,
        isRandom: false,
        useBangumiSeasonEp: false
      };
    }
    const nextP: number = pickSlotIndex(input.currentPartIdx, input.partCount, norm, input.randomUnit);
    if (nextP >= 0) {
      if (input.isBangumi && nextP < input.bangumiSeasonEpCount) {
        return { kind: 'season', index: nextP, isRandom: isRand, useBangumiSeasonEp: true };
      }
      return { kind: 'part', index: nextP, isRandom: isRand, useBangumiSeasonEp: false };
    }
    if (!input.isBangumi && hasSeason) {
      const nextSeasonFromPart: number = pickSlotIndex(input.currentSeasonIdx, input.seasonCount, norm, input.randomUnit);
      if (nextSeasonFromPart >= 0) {
        return { kind: 'season', index: nextSeasonFromPart, isRandom: isRand, useBangumiSeasonEp: false };
      }
    }
    return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
  }
  if (hasSeason) {
    const nextE: number = pickSlotIndex(input.currentSeasonIdx, input.seasonCount, norm, input.randomUnit);
    if (nextE >= 0) {
      return { kind: 'season', index: nextE, isRandom: isRand, useBangumiSeasonEp: false };
    }
    return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
  }
  if (input.allowRelated && input.relatedCount > 0) {
    const unit: number = (input.randomUnit !== undefined && Number.isFinite(input.randomUnit))
      ? Math.max(0, Math.min(0.999999, input.randomUnit))
      : Math.random();
    const pickIdx: number = isRand ? Math.floor(unit * input.relatedCount) : 0;
    return { kind: 'related', index: pickIdx, isRandom: isRand, useBangumiSeasonEp: false };
  }
  return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
}

export interface PlayerAutoNextCandidateSources {
  mode: string;
  allowRelated: boolean;
  playlistItems: VideoCardItem[];
  playlistIdx: number;
  pages: VideoPagePart[];
  currentCid: number;
  isBangumi: boolean;
  bangumiSeasonEpisodes: VideoSeasonEpisode[];
  seasonEpisodes: VideoSeasonEpisode[];
  currentSeasonIdx: number;
  related: VideoCardItem[];
  randomUnit?: number;
}

/**
 * 统一构造下一连播候选项（将 4 级槽位定位与模型封装下沉至纯规则层，避免宿主 PlayerPage 膨胀）。
 */
export function resolvePlayerAutoNextCandidate(src: PlayerAutoNextCandidateSources): PlayerAutoNextCandidate | null {
  let curP: number = -1;
  if (src.pages.length > 1) {
    for (let i = 0; i < src.pages.length; i++) {
      if (src.pages[i].cid === src.currentCid) {
        curP = i;
        break;
      }
    }
  }
  const slot: PlayerAutoNextSlotResult = pickPlayerAutoNextSlot({
    mode: src.mode,
    allowRelated: src.allowRelated,
    playlistCount: src.playlistItems.length,
    playlistIdx: src.playlistIdx,
    partCount: src.pages.length,
    currentPartIdx: curP,
    isBangumi: src.isBangumi,
    bangumiSeasonEpCount: src.bangumiSeasonEpisodes.length,
    seasonCount: src.seasonEpisodes.length,
    currentSeasonIdx: src.currentSeasonIdx,
    relatedCount: src.related.length,
    randomUnit: src.randomUnit
  });
  if (slot.kind === '' || slot.index < 0) {
    return null;
  }
  if (slot.kind === 'playlist') {
    const it: VideoCardItem = src.playlistItems[slot.index];
    return {
      kind: 'playlist',
      title: it.title !== '' ? it.title : ('列表第 ' + (slot.index + 1) + ' 项'),
      isRandom: slot.isRandom,
      playlistNextIdx: slot.index,
      videoItem: it,
      part: null,
      seasonEp: null
    };
  }
  if (slot.kind === 'part') {
    const pt: VideoPagePart = src.pages[slot.index];
    return {
      kind: 'part',
      title: 'P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''),
      isRandom: slot.isRandom,
      playlistNextIdx: -1,
      videoItem: null,
      part: pt,
      seasonEp: null
    };
  }
  if (slot.kind === 'season') {
    const ep: VideoSeasonEpisode = slot.useBangumiSeasonEp
      ? src.bangumiSeasonEpisodes[slot.index]
      : src.seasonEpisodes[slot.index];
    return {
      kind: 'season',
      title: ep.title !== '' ? ep.title : ('第 ' + (slot.index + 1) + ' 集'),
      isRandom: slot.isRandom,
      playlistNextIdx: -1,
      videoItem: null,
      part: null,
      seasonEp: ep
    };
  }
  const rel: VideoCardItem = src.related[slot.index];
  return {
    kind: 'related',
    title: rel.title,
    isRandom: slot.isRandom,
    playlistNextIdx: -1,
    videoItem: rel,
    part: null,
    seasonEp: null
  };
}

export type AutoNextCountdownTickAction = 'clear' | 'defer_comments' | 'execute' | 'tick';

export interface AutoNextCountdownTickInput {
  pageActive: boolean;
  pageDisposed: boolean;
  appBackgrounded: boolean;
  isPlaying: boolean;
  bannerMode: PlayerAutoNextBannerMode | '';
  playLoopMode: string;
  targetKind: PlayerAutoNextTargetKind | '';
  autoPlayNext: boolean;
  pauseAutoNextOnComments: boolean;
  isPortraitFullscreen?: boolean;
  portraitFsNoAutoNextRelated?: boolean;
  isReadingComments: boolean;
  hasBlockingOverlay: boolean;
  remainSec: number;
}

/**
 * 1Hz 自动连播倒计时步进纯裁决函数（消除 PlayerPage 定时器内联分支并支持单测覆盖）。
 */
export function resolveAutoNextCountdownTick(input: AutoNextCountdownTickInput): AutoNextCountdownTickAction {
  if (input.pageDisposed || !input.pageActive || input.appBackgrounded || input.isPlaying ||
    input.bannerMode !== 'countdown' || input.targetKind === '') {
    return 'clear';
  }
  if (input.playLoopMode === 'pause' || input.playLoopMode === 'single' ||
    (input.targetKind === 'related' && !resolvePlayerAllowRelatedAutoNext(
      input.autoPlayNext,
      input.isPortraitFullscreen === true,
      input.portraitFsNoAutoNextRelated === true
    ))) {
    return 'clear';
  }
  if (input.pauseAutoNextOnComments && input.isReadingComments) {
    return 'defer_comments';
  }
  if (input.hasBlockingOverlay) {
    return 'clear';
  }
  return input.remainSec <= 1 ? 'execute' : 'tick';
}

export interface ManualPartOrSeasonStepInput {
  direction: -1 | 1;
  playLoopMode: string;
  partCount: number;
  currentPartIdx: number;
  seasonCount: number;
  currentSeasonIdx: number;
}

export interface ManualPartOrSeasonStepResult {
  targetKind: '' | 'part' | 'season';
  targetIdx: number;
  boundaryToast: string;
}

/**
 * 播放页与外部媒体键（耳机/播控中心）统一的手动「上一集 / 下一集」分 P + 合集步进仲裁：
 * - 仅在 `list_loop`（列表循环）下允许首尾回绕，`list`（顺序播放）与其余模式到达首尾直接收敛并给出边界提示；
 * - 若当前视频同时是多 P 且隶属多集合集，在 P 末点「下一集」自动步进至合集下一集，在 P1 点「上一集」自动回退至合集上一集。
 */
export function resolveManualPartOrSeasonStep(input: ManualPartOrSeasonStepInput): ManualPartOrSeasonStepResult {
  const wrap: boolean = shouldWrapLoopNavigation(input.playLoopMode);
  const hasParts: boolean = input.partCount > 1 && input.currentPartIdx >= 0 && input.currentPartIdx < input.partCount;
  const hasSeason: boolean = input.seasonCount > 1 && input.currentSeasonIdx >= 0 && input.currentSeasonIdx < input.seasonCount;
  if (input.direction > 0) {
    if (hasParts) {
      if (input.currentPartIdx + 1 < input.partCount) {
        return { targetKind: 'part', targetIdx: input.currentPartIdx + 1, boundaryToast: '' };
      }
      if (!hasSeason) {
        return wrap
          ? { targetKind: 'part', targetIdx: 0, boundaryToast: '' }
          : { targetKind: '', targetIdx: -1, boundaryToast: '已经是最后一 P 了' };
      }
    }
    if (hasSeason) {
      if (input.currentSeasonIdx + 1 < input.seasonCount) {
        return { targetKind: 'season', targetIdx: input.currentSeasonIdx + 1, boundaryToast: '' };
      }
      return wrap
        ? { targetKind: 'season', targetIdx: 0, boundaryToast: '' }
        : { targetKind: '', targetIdx: -1, boundaryToast: '已经是最后一集了' };
    }
    return { targetKind: '', targetIdx: -1, boundaryToast: '' };
  }
  if (hasParts) {
    if (input.currentPartIdx > 0) {
      return { targetKind: 'part', targetIdx: input.currentPartIdx - 1, boundaryToast: '' };
    }
    if (!hasSeason) {
      return wrap
        ? { targetKind: 'part', targetIdx: input.partCount - 1, boundaryToast: '' }
        : { targetKind: '', targetIdx: -1, boundaryToast: '已经是第 1 P 了' };
    }
  }
  if (hasSeason) {
    if (input.currentSeasonIdx > 0) {
      return { targetKind: 'season', targetIdx: input.currentSeasonIdx - 1, boundaryToast: '' };
    }
    return wrap
      ? { targetKind: 'season', targetIdx: input.seasonCount - 1, boundaryToast: '' }
      : { targetKind: '', targetIdx: -1, boundaryToast: '已经是第 1 集了' };
  }
  return { targetKind: '', targetIdx: -1, boundaryToast: '' };
}
