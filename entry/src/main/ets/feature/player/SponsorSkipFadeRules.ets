import { TimerBag, TimerScheduler } from './PlayerSessionScope';

/** 跳过空降片段时淡出淡入画面过渡默认开关（默认开启，可在「空降助手」设置中随时关闭恢复瞬时硬切） */
export const SPONSOR_SKIP_FADE_DEFAULT: boolean = true;

/** 跳过距离小于此阈值（ms）时画面几乎无跳变，直接定位不插黑幕过渡 */
export const SPONSOR_SKIP_FADE_MIN_JUMP_MS: number = 350;

export type SponsorSkipFadePhase =
  | 'idle'
  | 'mounting'
  | 'fading_out'
  | 'holding_black'
  | 'fading_in';

export interface SponsorSkipFadeTiming {
  /** 新挂载黑幕后等待 1 帧落树再启动 animateTo，避免 ArkUI 同帧插入跳过淡出动画 */
  mountLeadMs: number;
  /** 画面平滑淡出至黑幕的时长（ms） */
  fadeOutMs: number;
  /** seekDone / 进度着陆后等待 HWC 新帧刷新上屏并吸收连续相邻片段的缓冲时长（ms） */
  postLandSettleMs: number;
  /** 黑幕最大驻留兜底超时（ms），防止弱网缓冲或底层漏发 seekDone 导致黑屏卡死 */
  maxHoldBlackMs: number;
  /** 画面从黑幕柔和淡入展现新画面的时长（ms） */
  fadeInMs: number;
}

export interface SponsorSkipFadeGuardInput {
  sponsorSkipFadeOn: boolean;
  reduceMotion: boolean;
  backgroundOnly: boolean;
  audioOnlyMode: boolean;
  pageActive: boolean;
  suppressVisualTransition: boolean;
  firstFrameReady: boolean;
  fromMs: number;
  targetMs: number;
}

export interface SponsorSkipFadeCallbacks {
  /** 同步视觉层挂载状态与目标不透明度；durationMs <= 0 表示立即生效，> 0 表示按指定时长执行透明度动画 */
  onVisualState: (
    visible: boolean,
    targetOpacity: number,
    durationMs: number,
    phase: SponsorSkipFadePhase
  ) => void;
  /** 黑幕完全遮蔽后（或退后台取消冲刷时）执行实际播放器定位 */
  onExecuteSeek: (targetMs: number) => void;
}

export function normalizeSponsorSkipFadeOn(raw: boolean | undefined): boolean {
  return raw !== undefined ? raw === true : SPONSOR_SKIP_FADE_DEFAULT;
}

/**
 * 判定当前空降跳过是否应启用画面淡出淡入过渡：
 * - 尊重用户开关 `sponsorSkipFadeOn` 与全局减弱动效 `reduceMotion`；
 * - 后台播放、纯听视频模式、页面失活、首帧未出或正处于 Hero/旋转/切集/收起/系统画中画转场窗口时直接瞬时跳转，绝不阻塞或叠加黑幕；
 * - 跳变跨度过小（< 350ms）时直接定位避免无意义闪黑。
 */
export function shouldUseSponsorSkipFade(input: SponsorSkipFadeGuardInput): boolean {
  if (!input.sponsorSkipFadeOn || input.reduceMotion) {
    return false;
  }
  if (input.backgroundOnly || input.audioOnlyMode || !input.pageActive) {
    return false;
  }
  if (input.suppressVisualTransition || !input.firstFrameReady) {
    return false;
  }
  if (!Number.isFinite(input.targetMs) || input.targetMs < 0) {
    return false;
  }
  if (Number.isFinite(input.fromMs) && input.fromMs >= 0 &&
    Math.abs(input.targetMs - input.fromMs) < SPONSOR_SKIP_FADE_MIN_JUMP_MS) {
    return false;
  }
  return true;
}

/**
 * 按全局三档动画速度（fast / balanced / elegant）与舞台形态解析空降淡出淡入时序：
 * - 快出柔入（fadeOut 短于 fadeIn），既利落遮蔽硬切闪眼又不拖慢节奏；
 * - 小窗（compactStage=true）略微收紧时长以契合浮动窗轻快体感。
 */
export function resolveSponsorSkipFadeTiming(
  animationSpeed: string,
  compactStage: boolean = false
): SponsorSkipFadeTiming {
  const clean: string = animationSpeed.trim().toLowerCase();
  let fadeOutMs: number = 120;
  let postLandSettleMs: number = 28;
  let maxHoldBlackMs: number = 620;
  let fadeInMs: number = 180;
  if (clean === 'fast') {
    fadeOutMs = 80;
    postLandSettleMs = 20;
    maxHoldBlackMs = 460;
    fadeInMs = 120;
  } else if (clean === 'elegant') {
    fadeOutMs = 165;
    postLandSettleMs = 32;
    maxHoldBlackMs = 760;
    fadeInMs = 240;
  }
  if (compactStage) {
    fadeOutMs = Math.max(65, Math.round(fadeOutMs * 0.85));
    fadeInMs = Math.max(95, Math.round(fadeInMs * 0.85));
    maxHoldBlackMs = Math.max(400, Math.round(maxHoldBlackMs * 0.88));
  }
  return {
    mountLeadMs: 16,
    fadeOutMs: fadeOutMs,
    postLandSettleMs: postLandSettleMs,
    maxHoldBlackMs: maxHoldBlackMs,
    fadeInMs: fadeInMs
  };
}

/**
 * 跳过空降片段淡出淡入过渡状态机（零 HarmonyOS SDK 依赖，可直接在 Node 回归单测中全覆盖验证）：
 * - 状态流转：idle -> mounting(16ms 零闪落树) -> fading_out(0->1) -> holding_black(执行 seek 并等 seekDone/兜底超时) -> fading_in(1->0) -> idle；
 * - 连续/重叠空降片段无缝合并：在 mounting/fading_out 期覆盖目标点，在 holding_black 期保持黑幕直发新 seek，零二次闪屏；
 * - 完整防卡黑与并发打断语义：cancel(false) 丢弃陈旧跳转（切视频/手动拖条/退页），cancel(true) 冲刷未发跳转并立即撤幕（退后台/切听视频）。
 */
export class SponsorSkipFadeStateMachine {
  private readonly callbacks: SponsorSkipFadeCallbacks;
  private readonly timers: TimerBag;
  private readonly nowMs: () => number;

  private phase: SponsorSkipFadePhase = 'idle';
  private seq: number = 0;
  private pendingTargetMs: number = -1;
  private activeSeekTargetMs: number = -1;
  private holdStartedAtMs: number = 0;
  private timing: SponsorSkipFadeTiming = resolveSponsorSkipFadeTiming('balanced', false);
  private disposed: boolean = false;

  constructor(
    callbacks: SponsorSkipFadeCallbacks,
    scheduler?: TimerScheduler,
    nowMs?: () => number
  ) {
    this.callbacks = callbacks;
    this.timers = new TimerBag(scheduler);
    this.nowMs = nowMs !== undefined ? nowMs : (): number => Date.now();
  }

  getPhase(): SponsorSkipFadePhase {
    return this.phase;
  }

  isActive(): boolean {
    return this.phase !== 'idle';
  }

  getPendingTargetMs(): number {
    return this.pendingTargetMs;
  }

  getActiveSeekTargetMs(): number {
    return this.activeSeekTargetMs;
  }

  trigger(targetMs: number, timing: SponsorSkipFadeTiming): void {
    if (this.disposed) {
      return;
    }
    const safeTarget: number = Number.isFinite(targetMs) ? Math.max(0, Math.round(targetMs)) : 0;
    this.timing = timing;

    if (this.phase === 'mounting' || this.phase === 'fading_out') {
      // 淡出在途命中重叠或更晚片段：直接刷新目标点，维持单次连贯淡出
      this.pendingTargetMs = safeTarget;
      return;
    }

    if (this.phase === 'holding_black') {
      // 已处于全黑掩护态且紧接着命中相邻片段：保持黑幕零闪断，直接发出新 seek 并重置兜底看门狗
      this.timers.clearAll();
      this.seq += 1;
      const mySeq: number = this.seq;
      this.pendingTargetMs = safeTarget;
      this.enterHoldingBlack(mySeq);
      return;
    }

    if (this.phase === 'fading_in') {
      // 淡入揭幕途中再次触发空降：黑幕仍在树上，跳过 mounting 从当前半透态柔和压回全黑
      this.timers.clearAll();
      this.seq += 1;
      const mySeq: number = this.seq;
      this.phase = 'fading_out';
      this.pendingTargetMs = safeTarget;
      this.activeSeekTargetMs = -1;
      const reverseDur: number = Math.max(40, Math.round(timing.fadeOutMs * 0.75));
      this.callbacks.onVisualState(true, 1.0, reverseDur, 'fading_out');
      this.timers.schedule('fade_out', reverseDur, () => {
        this.enterHoldingBlack(mySeq);
      });
      return;
    }

    // idle -> mounting -> fading_out
    this.timers.clearAll();
    this.seq += 1;
    const mySeq: number = this.seq;
    this.phase = 'mounting';
    this.pendingTargetMs = safeTarget;
    this.activeSeekTargetMs = -1;
    this.callbacks.onVisualState(true, 0.0, 0, 'mounting');
    const leadMs: number = Math.max(0, Math.round(timing.mountLeadMs));
    if (leadMs <= 0) {
      this.beginFadeOut(mySeq);
    } else {
      this.timers.schedule('mount_lead', leadMs, () => {
        this.beginFadeOut(mySeq);
      });
    }
  }

  notifySeekLanded(landedMs: number): void {
    if (this.disposed || this.phase !== 'holding_black') {
      return;
    }
    const elapsed: number = Math.max(0, this.nowMs() - this.holdStartedAtMs);
    if (elapsed < 12 &&
      Number.isFinite(landedMs) &&
      landedMs >= 0 &&
      this.activeSeekTargetMs >= 0 &&
      Math.abs(landedMs - this.activeSeekTargetMs) > 4000) {
      // 过滤跳转前残留的陈旧 seekDone 回调，避免新跳转尚未落位就过早揭幕
      return;
    }
    if (this.timers.has('hold_settle')) {
      return;
    }
    const mySeq: number = this.seq;
    this.timers.cancel('hold_max');
    const settleMs: number = Math.max(0, Math.round(this.timing.postLandSettleMs));
    if (settleMs <= 0) {
      this.beginFadeIn(mySeq);
    } else {
      this.timers.schedule('hold_settle', settleMs, () => {
        this.beginFadeIn(mySeq);
      });
    }
  }

  notifyTimeProgress(currentMs: number): void {
    if (this.disposed || this.phase !== 'holding_black' || this.activeSeekTargetMs < 0) {
      return;
    }
    if (this.timers.has('hold_settle')) {
      return;
    }
    if (!Number.isFinite(currentMs) || currentMs < 0) {
      return;
    }
    const elapsed: number = Math.max(0, this.nowMs() - this.holdStartedAtMs);
    if (elapsed < Math.max(20, this.timing.postLandSettleMs)) {
      return;
    }
    if (currentMs >= this.activeSeekTargetMs - 1500 && currentMs <= this.activeSeekTargetMs + 5000) {
      this.notifySeekLanded(currentMs);
    }
  }

  cancel(flushPendingSeek: boolean): void {
    const pending: number = this.pendingTargetMs;
    const wasActive: boolean = this.phase !== 'idle';
    this.seq += 1;
    this.timers.clearAll();
    this.phase = 'idle';
    this.pendingTargetMs = -1;
    this.activeSeekTargetMs = -1;
    this.holdStartedAtMs = 0;
    if (wasActive) {
      this.callbacks.onVisualState(false, 0.0, 0, 'idle');
    }
    if (flushPendingSeek && pending >= 0 && !this.disposed) {
      this.callbacks.onExecuteSeek(pending);
    }
  }

  dispose(): void {
    this.disposed = true;
    this.seq += 1;
    this.timers.dispose();
    this.phase = 'idle';
    this.pendingTargetMs = -1;
    this.activeSeekTargetMs = -1;
    this.holdStartedAtMs = 0;
  }

  private beginFadeOut(mySeq: number): void {
    if (this.disposed || mySeq !== this.seq || this.phase !== 'mounting') {
      return;
    }
    this.phase = 'fading_out';
    const dur: number = Math.max(40, Math.round(this.timing.fadeOutMs));
    this.callbacks.onVisualState(true, 1.0, dur, 'fading_out');
    this.timers.schedule('fade_out', dur, () => {
      this.enterHoldingBlack(mySeq);
    });
  }

  private enterHoldingBlack(mySeq: number): void {
    if (this.disposed || mySeq !== this.seq) {
      return;
    }
    const seekTarget: number = this.pendingTargetMs;
    this.pendingTargetMs = -1;
    this.activeSeekTargetMs = seekTarget;
    this.phase = 'holding_black';
    this.holdStartedAtMs = this.nowMs();
    this.timers.clearAll();
    const maxHold: number = Math.max(120, Math.round(this.timing.maxHoldBlackMs));
    this.timers.schedule('hold_max', maxHold, () => {
      this.beginFadeIn(mySeq);
    });
    if (seekTarget >= 0) {
      this.callbacks.onExecuteSeek(seekTarget);
    }
  }

  private beginFadeIn(mySeq: number): void {
    if (this.disposed || mySeq !== this.seq || this.phase !== 'holding_black') {
      return;
    }
    this.timers.cancel('hold_settle');
    this.timers.cancel('hold_max');
    this.phase = 'fading_in';
    this.activeSeekTargetMs = -1;
    const dur: number = Math.max(50, Math.round(this.timing.fadeInMs));
    this.callbacks.onVisualState(true, 0.0, dur, 'fading_in');
    this.timers.schedule('fade_in', dur + 24, () => {
      this.finishFadeIn(mySeq);
    });
  }

  private finishFadeIn(mySeq: number): void {
    if (this.disposed || mySeq !== this.seq || this.phase !== 'fading_in') {
      return;
    }
    this.timers.cancel('fade_in');
    this.phase = 'idle';
    this.callbacks.onVisualState(false, 0.0, 0, 'idle');
  }
}
