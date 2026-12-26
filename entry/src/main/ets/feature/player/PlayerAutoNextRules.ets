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
  inBackgroundOrPip: boolean;
  isReadingComments: boolean;
  hasCandidate: boolean;
  candidateKind: PlayerAutoNextTargetKind | '';
  isRandomRelated: boolean;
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
  if (input.candidateKind === 'related' && !input.autoPlayNext) {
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
  if (mode === 'random') {
    const unit: number = (randomUnit !== undefined && Number.isFinite(randomUnit))
      ? Math.max(0, Math.min(0.999999, randomUnit))
      : Math.random();
    let r: number = Math.floor(unit * len);
    if (r === cur) {
      r = (cur + 1) % len;
    }
    return r;
  }
  const step: number = mode === 'reverse' ? -1 : 1;
  const next: number = cur + step;
  return next >= 0 && next < len ? next : -1;
}

/**
 * 统一 4 级优先级的连播目标槽位选择器（外部队列 -> 分 P / 番剧分集 -> 合集/系列 -> 非合集相关推荐）。
 */
export function pickPlayerAutoNextSlot(input: PlayerAutoNextSlotInput): PlayerAutoNextSlotResult {
  if (input.mode === 'pause' || input.mode === 'single') {
    return { kind: '', index: -1, isRandom: false, useBangumiSeasonEp: false };
  }
  const isRand: boolean = input.mode === 'random';
  if (input.playlistCount > 1 && input.playlistIdx >= 0) {
    const nextIdx: number = pickSlotIndex(input.playlistIdx, input.playlistCount, input.mode, input.randomUnit);
    if (nextIdx >= 0) {
      return { kind: 'playlist', index: nextIdx, isRandom: isRand, useBangumiSeasonEp: false };
    }
  }
  if (input.partCount > 1 && input.currentPartIdx >= 0) {
    const nextP: number = pickSlotIndex(input.currentPartIdx, input.partCount, input.mode, input.randomUnit);
    if (nextP >= 0) {
      if (input.isBangumi && nextP < input.bangumiSeasonEpCount) {
        return { kind: 'season', index: nextP, isRandom: isRand, useBangumiSeasonEp: true };
      }
      return { kind: 'part', index: nextP, isRandom: isRand, useBangumiSeasonEp: false };
    }
  }
  if (input.seasonCount > 1 && input.currentSeasonIdx >= 0) {
    const nextE: number = pickSlotIndex(input.currentSeasonIdx, input.seasonCount, input.mode, input.randomUnit);
    if (nextE >= 0) {
      return { kind: 'season', index: nextE, isRandom: isRand, useBangumiSeasonEp: false };
    }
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
    (input.targetKind === 'related' && !input.autoPlayNext)) {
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
