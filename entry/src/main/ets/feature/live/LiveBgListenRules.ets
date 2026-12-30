/**
 * 直播独立播放开关与后台听直播纯逻辑规则模块（零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一收口直播与点播的后台播放（liveBgPlay / bgPlay）与后台听模式（liveAutoBgListenOnLeave / autoBgListenOnLeave）分流仲裁；
 * - 统一收口直播间后台播放策略（手动页内听直播 vs 自动系统后台听直播 vs 常规直播播放）；
 * - 统一收口直播间退后台自动画中画与「后台听直播模式」优先级（开启后台听直播时直播不自动抢占系统画中画，不破坏视频自动画中画）；
 * - 统一收口直播间离开返回应用内（播控挂起/续听）、直接上滑退至系统后台（纯音频续听）与切回前台恢复画面的完整状态转移。
 */

import { VideoCardItem } from '../../common/Types';
import {
  AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL,
  AV_BG_PLAY_POLICY_DEFAULT,
  AutoBgListenLeaveAction,
  AvBgPlayPolicy
} from '../player/PlayerAudioModeRules';

export type LiveAutoBgListenSystemBgAction =
  | 'none'
  | 'keep_audio_playing'
  | 'suspend_audio_paused';

export interface LiveAutoBgListenLeaveInput {
  liveAutoBgListenOnLeave: boolean;
  liveBgPlayEnabled: boolean;
  roomId: number;
  remoteCastActive: boolean;
  hasPlayError: boolean;
  wasPlaying: boolean;
  awaitingManualStart: boolean;
  hasLiveMediaReady: boolean;
  externalAudioPlaying?: boolean;
}

export interface LiveAutoBgListenSystemBgInput {
  liveAutoBgListenOnLeave: boolean;
  liveBgPlayEnabled: boolean;
  alreadyAudioOnly: boolean;
  autoBgListenSystemBgActive: boolean;
  pipActiveOrArmed: boolean;
  remoteCastActive: boolean;
  pageDisposedOrPopped: boolean;
  hasPlayError: boolean;
  hasLiveMediaReady: boolean;
  wasPlaying: boolean;
  awaitingManualStart?: boolean;
  externalAudioPlaying?: boolean;
}

export interface LiveAutoBgListenFgRestoreInput {
  autoBgListenSystemBgActive: boolean;
  liveBgPlayEnabled: boolean;
  autoResumeOnForeground: boolean;
  wasPlayingBeforeBg: boolean;
  currentlyPlayingInBg: boolean;
  userPausedInBg: boolean;
  bgInterruptedByAudioFocus?: boolean;
}

export interface LiveAutoBgListenFgRestoreDecision {
  shouldRestoreVideo: boolean;
  wantAutoPlay: boolean;
}

export interface LiveAudioHandoffCardInput {
  roomId: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  areaName: string;
}

/** 底层播放器按流类型分流解析「后台播放」开关：直播流读取 liveBgPlay，点播/番剧/Story 读取 bgPlay */
export function liveResolveEffectiveBgPlay(
  isLiveStream: boolean,
  vodBgPlay: boolean,
  liveBgPlay: boolean
): boolean {
  return isLiveStream ? liveBgPlay : vodBgPlay;
}

/** 底层播放器按流类型分流解析「后台听」开关：直播流读取 liveAutoBgListenOnLeave，点播/番剧/Story 读取 autoBgListenOnLeave */
export function liveResolveEffectiveAutoBgListen(
  isLiveStream: boolean,
  vodAutoBgListen: boolean,
  liveAutoBgListen: boolean
): boolean {
  return isLiveStream ? liveAutoBgListen : vodAutoBgListen;
}

/**
 * 直播间底层 AvPlayerController 后台播放策略：
 * - 用户手动切入页内「听直播」（audioOnlyMode=true 且非自动系统后台听）走默认策略，始终允许后台纯音频续听；
 * - 常规直播画面态与自动系统退后台听直播态走 'bg_listen_managed'，
 *   确保上滑退后台 INACTIVE 预热与 HIDDEN 切换瞬间即由 liveBgPlay 或 liveAutoBgListenOnLeave 精确授权，零先停后播竞态。
 */
export function liveResolveBgPlayPolicy(
  audioOnlyMode: boolean,
  autoBgListenSystemBg: boolean
): AvBgPlayPolicy {
  if (audioOnlyMode && !autoBgListenSystemBg) {
    return AV_BG_PLAY_POLICY_DEFAULT;
  }
  return AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL;
}

/**
 * 直播间退后台自动系统画中画登记仲裁：
 * 开启独立的「后台听直播模式」后，直播间退后台优先走纯音频听直播，不再自动登记直播系统画中画（不改动点播的自动画中画设置）。
 */
export function liveShouldArmAutoSystemPip(
  autoSystemPipOnBackground: boolean,
  liveAutoBgListenOnLeave: boolean
): boolean {
  return autoSystemPipOnBackground && !liveAutoBgListenOnLeave;
}

/**
 * 离开直播间返回应用内其他界面时的「后台听直播」仲裁：
 * - 默认关闭（liveAutoBgListenOnLeave=false）严格维持既有退页停止行为；
 * - 未点击起播（awaitingManualStart=true 且未播放）直接返回时绝不弹出幽灵播控条；
 * - 开启且具备有效直播流、非投屏/非报错时，移交全局「听」引擎并拉起听直播播控条：
 *   liveBgPlay=true 且离开前在播 -> handoff_playing（无缝续听）；
 *   liveBgPlay=false 或离开前已暂停 -> handoff_paused（低功耗暂停挂起，一点即播或点此回直播）。
 */
export function liveResolveAutoBgListenOnLeave(
  input: LiveAutoBgListenLeaveInput
): AutoBgListenLeaveAction {
  if (
    !input.liveAutoBgListenOnLeave ||
    input.roomId <= 0 ||
    input.remoteCastActive ||
    input.hasPlayError ||
    !input.hasLiveMediaReady
  ) {
    return 'none';
  }
  if ((input.awaitingManualStart || input.externalAudioPlaying === true) && !input.wasPlaying) {
    return 'none';
  }
  return (input.liveBgPlayEnabled && input.wasPlaying) ? 'handoff_playing' : 'handoff_paused';
}

/**
 * 直播间直接上滑切入系统后台时的「后台听直播」状态转移：
 * - 用户已手动切入页内「听直播」、已激活/登记系统画中画、正在投屏或处于报错/离页态时绝不越权干预；
 * - 未起播的手动待播态或全局听音频仍在播其他内容时返回 `'none'`，不干扰现有后台音频；
 * - 开启「后台听直播模式」且退后台前正在播放时，保留现有直播流零中断续听并卸载视频渲染画布（keep_audio_playing）；
 * - 退后台前用户已主动暂停（wasPlaying=false）时进入暂停态听直播，绝不越权起播（suspend_audio_paused）。
 */
export function liveResolveAutoBgListenOnSystemBg(
  input: LiveAutoBgListenSystemBgInput
): LiveAutoBgListenSystemBgAction {
  if (
    !input.liveAutoBgListenOnLeave ||
    input.alreadyAudioOnly ||
    input.autoBgListenSystemBgActive ||
    input.pipActiveOrArmed ||
    input.remoteCastActive ||
    input.pageDisposedOrPopped ||
    input.hasPlayError ||
    !input.hasLiveMediaReady
  ) {
    return 'none';
  }
  if ((input.awaitingManualStart === true || input.externalAudioPlaying === true) && !input.wasPlaying) {
    return 'none';
  }
  return (input.liveBgPlayEnabled && input.wasPlaying) ? 'keep_audio_playing' : 'suspend_audio_paused';
}

/**
 * 系统后台返回直播间前台时的自动恢复画面决策：
 * - 仅针对因系统后台自动进入听直播态的会话恢复画面，严禁篡改用户手动开启的页内「听直播」；
 * - 后台期间若用户在锁屏/耳机主动暂停或被其他音频焦点打断，恢复画面区域但保持暂停不越权起播；
 * - 若后台仍在持续听直播，恢复画面后继续无缝播放；否则遵从「切回前台自动续播」开关。
 */
export function liveResolveAutoBgListenOnForeground(
  input: LiveAutoBgListenFgRestoreInput
): LiveAutoBgListenFgRestoreDecision {
  if (!input.autoBgListenSystemBgActive) {
    return {
      shouldRestoreVideo: false,
      wantAutoPlay: false
    };
  }
  let wantAutoPlay: boolean = false;
  if (!input.userPausedInBg && input.bgInterruptedByAudioFocus !== true) {
    if (input.currentlyPlayingInBg) {
      wantAutoPlay = true;
    } else if (!input.liveBgPlayEnabled) {
      wantAutoPlay = input.wasPlayingBeforeBg && input.autoResumeOnForeground;
    }
  }
  return {
    shouldRestoreVideo: true,
    wantAutoPlay: wantAutoPlay
  };
}

/** 构造直播间移交全局「听」引擎的标准 VideoCardItem 快照 */
export function liveBuildAudioHandoffCard(input: LiveAudioHandoffCardInput): VideoCardItem {
  const rid: number = Math.max(0, Math.floor(input.roomId));
  const cleanTitle: string = input.title.trim();
  return {
    id: 'live_bg_' + String(rid),
    bvid: '',
    aid: rid,
    cid: 0,
    title: cleanTitle !== '' ? cleanTitle : ('直播间 ' + String(rid)),
    cover: input.cover,
    ownerName: input.ownerName,
    ownerMid: input.ownerMid,
    ownerFace: input.ownerFace,
    viewCount: 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: 0,
    pubdate: 0,
    tname: input.areaName,
    badgeText: '直播',
    isLive: true,
    roomId: rid,
    progressSec: 0
  };
}

/** 格式化「进入直播间自动播放」设置副标题 */
export function formatLiveAutoPlaySettingsSubtitle(): string {
  return '独立于视频自动播放开关；关闭后进入直播间停留在封面，单击画面任意处即可开始播放';
}

/** 格式化「直播后台播放」设置副标题 */
export function formatLiveBgPlaySettingsSubtitle(liveBgPlay: boolean): string {
  if (liveBgPlay) {
    return '独立于视频后台播放开关；直播间与应用内直播小窗切至后台时继续播放';
  }
  return '独立于视频后台播放开关；关闭后直播间切至后台自动暂停（不影响视频后台播放与手动听直播）';
}

/** 格式化「后台听直播模式」设置副标题 */
export function formatLiveBgListenSettingsSubtitle(
  liveBgPlay: boolean,
  autoSystemPipOnBackground: boolean
): string {
  if (autoSystemPipOnBackground) {
    return liveBgPlay
      ? '独立于后台听视频；离开直播间自动拉起播控续听，上滑退后台优先进入纯音频听直播（不自动弹直播画中画，不影响视频画中画）'
      : '独立于后台听视频；离开直播间拉起播控暂停挂起，上滑退后台同样默认暂停不自动播放；在播控条或系统播控中心手动点播放后可后台听直播（不影响视频画中画）';
  }
  if (liveBgPlay) {
    return '独立于后台听视频；离开直播间返回应用内时自动拉起播控续听，直接上滑退至系统后台也会自动切入纯音频听直播；切回前台或点播控即恢复画面';
  }
  return '独立于后台听视频；离开直播间返回应用内时拉起播控并暂停挂起，直接上滑退至系统后台同样默认暂停不自动播放；在播控条或系统播控中心手动点播放后可后台听直播，切回前台自动恢复画面（不影响「直播后台播放」开关）';
}
