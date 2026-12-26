/**
 * Story 竖屏连刷 <-> PlayerPage（横屏全屏 / 详情页）活跃播放实例无重载移交纯规则与泛型通道仓库：
 * - 零 HarmonyOS SDK 依赖，可直接在 Node 回归单测中完整验证；
 * - 严格隔离双向通道（`story_to_player` / `player_to_story`）、媒体键校验（BV + CID）、TTL 自动止损回收与所有权转移；
 * - 统一仲裁移交资格、返回恢复策略（无缝接管 / 借出未归还自愈重载 / 旧桥兜底）与 Surface 重载保暂停不误起播规则。
 */

export type PlayerHandoffChannel = 'story_to_player' | 'player_to_story';

export const PLAYER_INSTANCE_HANDOFF_TTL_MS: number = 4500;

export interface PlayerInstanceHandoffPayload<TCtrl, TBundle> {
  channel: PlayerHandoffChannel;
  bvid: string;
  cid: number;
  ctrl: TCtrl;
  bundle: TBundle | null;
  isHdr: boolean;
  wasPlaying: boolean;
  posMs: number;
  durationMs: number;
  videoW: number;
  videoH: number;
  qualityId: number;
  acceptQualities: number[];
  playbackSpeed: number;
  savedAtMs: number;
}

export interface StoryToPlayerHandoffEligibilityInput {
  hasSlot: boolean;
  bvid: string;
  cid: number;
  slotBvid: string;
  slotCid: number;
  vrActive: boolean;
  canSeamlessHandoff: boolean;
  nativeState: string;
  isCompleted: boolean;
  willStartAudioOnly: boolean;
}

export interface PlayerToStoryHandoffEligibilityInput {
  hasAvCtrl: boolean;
  isLive: boolean;
  audioOnlyMode: boolean;
  vrModeActive: boolean;
  appInBackground: boolean;
  bvid: string;
  cid: number;
  originBvid: string;
  originCid: number;
  canSeamlessHandoff: boolean;
  nativeState: string;
  isCompleted: boolean;
  targetRouteIsStory: boolean;
}

export type StoryReturnRecoveryAction =
  'adopt_live' | 'reload_lent_slot' | 'resume_existing' | 'noop';

export interface StoryReturnRecoveryInput {
  claimedLiveHandoff: boolean;
  wasLentToPlayer: boolean;
  hasActiveSlot: boolean;
  hasFsReturn: boolean;
  fsReturnWasPlaying: boolean;
  fsReturnPosMs: number;
  slotLastPosMs: number;
}

export interface StoryReturnRecoveryDecision {
  action: StoryReturnRecoveryAction;
  autoPlay: boolean;
  resumeMs: number;
}

export type StorySurfaceLoadedAction = 'rebind_playing' | 'rebind_paused' | 'init_and_activate';

export function makePlayerHandoffKey(bvid: string, cid: number): string {
  const cleanBv: string = bvid.trim();
  const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
  return 'bv|' + cleanBv + '|' + String(cleanCid);
}

/**
 * 校验暂存实例是否与目标页面媒体一致：
 * - BV 号必须严格非空匹配；
 * - 双方均持有有效 CID 时必须严格一致（避免分 P 切换串台）；任一方 CID 未知（<= 0）时允许按 BV 承接并由调用方回填权威 CID。
 */
export function doesHandoffEntryMatchMedia(
  entryBvid: string,
  entryCid: number,
  reqBvid: string,
  reqCid: number
): boolean {
  const eBv: string = entryBvid.trim();
  const rBv: string = reqBvid.trim();
  if (eBv === '' || rBv === '' || eBv !== rBv) {
    return false;
  }
  const eCid: number = Number.isFinite(entryCid) && entryCid > 0 ? Math.floor(entryCid) : 0;
  const rCid: number = Number.isFinite(reqCid) && reqCid > 0 ? Math.floor(reqCid) : 0;
  if (eCid > 0 && rCid > 0) {
    return eCid === rCid;
  }
  return true;
}

/** 判断 Story 当前活跃槽位是否满足无缝移交播放实例给 PlayerPage 的前置条件。 */
export function canHandoffStorySlotToPlayer(input: StoryToPlayerHandoffEligibilityInput): boolean {
  if (!input.hasSlot || input.vrActive || input.willStartAudioOnly || !input.canSeamlessHandoff || input.isCompleted) {
    return false;
  }
  const bv: string = input.bvid.trim();
  if (bv === '' || !Number.isFinite(input.cid) || input.cid <= 0) {
    return false;
  }
  const slotBv: string = input.slotBvid.trim();
  if (slotBv !== '' && slotBv !== bv) {
    return false;
  }
  if (Number.isFinite(input.slotCid) && input.slotCid > 0 && Math.floor(input.slotCid) !== Math.floor(input.cid)) {
    return false;
  }
  return input.nativeState === 'playing' || input.nativeState === 'paused';
}

/** 判断 PlayerPage 退回 StoryPage 时是否满足将活跃播放实例原样归还的前置条件。 */
export function canHandoffPlayerToStory(input: PlayerToStoryHandoffEligibilityInput): boolean {
  if (!input.hasAvCtrl || input.isLive || input.audioOnlyMode || input.vrModeActive ||
    input.appInBackground || !input.targetRouteIsStory || !input.canSeamlessHandoff || input.isCompleted) {
    return false;
  }
  const bv: string = input.bvid.trim();
  const origBv: string = input.originBvid.trim();
  if (bv === '' || origBv === '' || bv !== origBv) {
    return false;
  }
  const cid: number = Number.isFinite(input.cid) ? Math.floor(input.cid) : 0;
  const origCid: number = Number.isFinite(input.originCid) ? Math.floor(input.originCid) : 0;
  if (cid <= 0) {
    return false;
  }
  if (origCid > 0 && cid !== origCid) {
    return false;
  }
  return input.nativeState === 'playing' || input.nativeState === 'paused';
}

/**
 * 决策 StoryPage.onShown 回到前台时的槽位恢复动作：
 * 1. 成功认领归还实例 -> 直接热换绑 Surface（零重载）；
 * 2. 实例曾借出给 PlayerPage 但未归还（如在全屏内切换了相关视频/开了小窗/进听视频/完播）-> 自愈重载当前槽位并衔接最新进度；
 * 3. 未借出但携带旧进度桥（如 VR 视频走兜底路径）-> 沿用旧槽位 seek + 续播；
 * 4. 其他常规前台返回 -> 保持默认 foregroundReturn 逻辑。
 */
export function resolveStoryReturnRecoveryAction(input: StoryReturnRecoveryInput): StoryReturnRecoveryDecision {
  if (input.claimedLiveHandoff && input.hasActiveSlot) {
    return {
      action: 'adopt_live',
      autoPlay: false,
      resumeMs: 0
    };
  }
  if (input.wasLentToPlayer && input.hasActiveSlot) {
    const resumeMs: number = input.hasFsReturn && Number.isFinite(input.fsReturnPosMs) && input.fsReturnPosMs > 0
      ? Math.floor(input.fsReturnPosMs)
      : (Number.isFinite(input.slotLastPosMs) && input.slotLastPosMs > 0 ? Math.floor(input.slotLastPosMs) : 0);
    const autoPlay: boolean = input.hasFsReturn ? input.fsReturnWasPlaying : true;
    return {
      action: 'reload_lent_slot',
      autoPlay: autoPlay,
      resumeMs: resumeMs
    };
  }
  if (input.hasActiveSlot && input.hasFsReturn) {
    const resumeMs: number = Number.isFinite(input.fsReturnPosMs) && input.fsReturnPosMs > 0
      ? Math.floor(input.fsReturnPosMs)
      : 0;
    return {
      action: 'resume_existing',
      autoPlay: input.fsReturnWasPlaying,
      resumeMs: resumeMs
    };
  }
  return {
    action: 'noop',
    autoPlay: false,
    resumeMs: 0
  };
}

/**
 * 决策 Story 活跃滑块在 XComponent / ColorSurfaceView 重新就绪时的 Surface 绑定行为：
 * - 正在播放且 wantPlay=true -> 热换绑 Surface 并检查前台恢复；
 * - 已暂停（如从横屏全屏暂停态无缝返回，随后 VPE 色彩表面重建）-> 仅热换绑 Surface 保持暂停态，严禁误触 activateSlide 强行起播；
 * - 其余冷启/未载状态 -> 正常 init + activateSlide。
 */
export function resolveStorySurfaceLoadedAction(
  isActiveSlot: boolean,
  wantPlay: boolean,
  loadState: string,
  nativeState: string
): StorySurfaceLoadedAction {
  if (!isActiveSlot) {
    return 'init_and_activate';
  }
  const settled: boolean = nativeState === 'playing' || nativeState === 'paused' || nativeState === 'prepared';
  if (!settled) {
    return 'init_and_activate';
  }
  if (wantPlay) {
    return 'rebind_playing';
  }
  if (loadState === 'paused' && nativeState === 'paused') {
    return 'rebind_paused';
  }
  return 'init_and_activate';
}

/**
 * 泛型双通道播放实例暂存仓库：
 * - 每个通道最多持有 1 个待认领实例，新写入自动安全释放同通道旧实例；
 * - 超时未认领（默认 4500ms）或认领键不匹配时自动静默释放底层播放器，杜绝原生实例与代理句柄泄漏。
 */
export class PlayerInstanceHandoffStore<TCtrl, TBundle> {
  private readonly isDisposedFn: (ctrl: TCtrl) => boolean;
  private readonly disposeCtrlFn: (ctrl: TCtrl) => void;
  private readonly scheduleTimerFn: (cb: () => void, ms: number) => number;
  private readonly cancelTimerFn: (id: number) => void;
  private readonly nowMsFn: () => number;

  private storyToPlayer: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = null;
  private storyToPlayerTimer: number = -1;
  private playerToStory: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = null;
  private playerToStoryTimer: number = -1;

  constructor(
    isDisposedFn: (ctrl: TCtrl) => boolean,
    disposeCtrlFn: (ctrl: TCtrl) => void,
    scheduleTimerFn: (cb: () => void, ms: number) => number = (cb: () => void, ms: number): number => setTimeout(cb, ms),
    cancelTimerFn: (id: number) => void = (id: number): void => { clearTimeout(id); },
    nowMsFn: () => number = (): number => Date.now()
  ) {
    this.isDisposedFn = isDisposedFn;
    this.disposeCtrlFn = disposeCtrlFn;
    this.scheduleTimerFn = scheduleTimerFn;
    this.cancelTimerFn = cancelTimerFn;
    this.nowMsFn = nowMsFn;
  }

  private getEntry(channel: PlayerHandoffChannel): PlayerInstanceHandoffPayload<TCtrl, TBundle> | null {
    return channel === 'story_to_player' ? this.storyToPlayer : this.playerToStory;
  }

  private setEntry(channel: PlayerHandoffChannel, entry: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null): void {
    if (channel === 'story_to_player') {
      this.storyToPlayer = entry;
    } else {
      this.playerToStory = entry;
    }
  }

  private getTimer(channel: PlayerHandoffChannel): number {
    return channel === 'story_to_player' ? this.storyToPlayerTimer : this.playerToStoryTimer;
  }

  private setTimer(channel: PlayerHandoffChannel, id: number): void {
    if (channel === 'story_to_player') {
      this.storyToPlayerTimer = id;
    } else {
      this.playerToStoryTimer = id;
    }
  }

  stash(
    payload: PlayerInstanceHandoffPayload<TCtrl, TBundle>,
    ttlMs: number = PLAYER_INSTANCE_HANDOFF_TTL_MS
  ): boolean {
    const channel: PlayerHandoffChannel = payload.channel;
    const prev: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = this.getEntry(channel);
    const sameCtrl: boolean = prev !== null && prev.ctrl === payload.ctrl;
    this.clearChannel(channel, !sameCtrl);
    if (this.isDisposedFn(payload.ctrl) || payload.bvid.trim() === '') {
      return false;
    }
    const safeTtl: number = Number.isFinite(ttlMs) && ttlMs > 0 ? Math.floor(ttlMs) : PLAYER_INSTANCE_HANDOFF_TTL_MS;
    const stored: PlayerInstanceHandoffPayload<TCtrl, TBundle> = {
      channel: channel,
      bvid: payload.bvid.trim(),
      cid: Number.isFinite(payload.cid) && payload.cid > 0 ? Math.floor(payload.cid) : 0,
      ctrl: payload.ctrl,
      bundle: payload.bundle,
      isHdr: payload.isHdr,
      wasPlaying: payload.wasPlaying,
      posMs: Number.isFinite(payload.posMs) && payload.posMs > 0 ? Math.floor(payload.posMs) : 0,
      durationMs: Number.isFinite(payload.durationMs) && payload.durationMs > 0 ? Math.floor(payload.durationMs) : 0,
      videoW: Number.isFinite(payload.videoW) && payload.videoW > 0 ? Math.floor(payload.videoW) : 0,
      videoH: Number.isFinite(payload.videoH) && payload.videoH > 0 ? Math.floor(payload.videoH) : 0,
      qualityId: Number.isFinite(payload.qualityId) && payload.qualityId > 0 ? Math.floor(payload.qualityId) : 0,
      acceptQualities: payload.acceptQualities.slice(),
      playbackSpeed: Number.isFinite(payload.playbackSpeed) && payload.playbackSpeed > 0 ? payload.playbackSpeed : 1.0,
      savedAtMs: payload.savedAtMs > 0 ? payload.savedAtMs : this.nowMsFn()
    };
    this.setEntry(channel, stored);
    const tid: number = this.scheduleTimerFn(() => {
      if (this.getEntry(channel) === stored) {
        this.setTimer(channel, -1);
        this.clearChannel(channel, true);
      }
    }, safeTtl);
    this.setTimer(channel, tid);
    return true;
  }

  claim(
    channel: PlayerHandoffChannel,
    bvid: string,
    cid: number,
    ttlMs: number = PLAYER_INSTANCE_HANDOFF_TTL_MS
  ): PlayerInstanceHandoffPayload<TCtrl, TBundle> | null {
    const cur: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = this.getEntry(channel);
    if (cur === null) {
      return null;
    }
    const safeTtl: number = Number.isFinite(ttlMs) && ttlMs > 0 ? Math.floor(ttlMs) : PLAYER_INSTANCE_HANDOFF_TTL_MS;
    const elapsed: number = this.nowMsFn() - cur.savedAtMs;
    if (elapsed > safeTtl) {
      this.clearChannel(channel, true);
      return null;
    }
    if (this.isDisposedFn(cur.ctrl)) {
      this.clearChannel(channel, false);
      return null;
    }
    if (!doesHandoffEntryMatchMedia(cur.bvid, cur.cid, bvid, cid)) {
      this.clearChannel(channel, true);
      return null;
    }
    this.clearChannel(channel, false);
    return cur;
  }

  peekHasLive(channel: PlayerHandoffChannel): boolean {
    const cur: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = this.getEntry(channel);
    return cur !== null && !this.isDisposedFn(cur.ctrl);
  }

  clearChannel(channel: PlayerHandoffChannel, releaseCtrl: boolean = true): void {
    const tid: number = this.getTimer(channel);
    if (tid >= 0) {
      this.cancelTimerFn(tid);
      this.setTimer(channel, -1);
    }
    const old: PlayerInstanceHandoffPayload<TCtrl, TBundle> | null = this.getEntry(channel);
    this.setEntry(channel, null);
    if (releaseCtrl && old !== null && !this.isDisposedFn(old.ctrl)) {
      this.disposeCtrlFn(old.ctrl);
    }
  }

  disposeAll(): void {
    this.clearChannel('story_to_player', true);
    this.clearChannel('player_to_story', true);
  }
}
