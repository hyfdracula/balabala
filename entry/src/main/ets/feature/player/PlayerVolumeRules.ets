/**
 * PlayerVolumeRules: pure volume-gesture math, stepless system+stream coordination,
 * AVVolumePanel warm-mount lifecycle policy, streamVolumeChange arbitration, and
 * stateful PlayerVolumeState controller.
 *
 * Pure ArkTS with zero HarmonyOS SDK imports so every invariant is covered by Node regression tests.
 */

export const VOL_MUTE_RATIO_EPS: number = 0.004;
export const VOL_MAX_RATIO_EPS: number = 0.996;
export const VOL_MIN_ACTIVE_FINE_GAIN: number = 0.04;
export const VOL_FINE_GAIN_EPS: number = 0.004;
export const VOL_EXTERNAL_SYNC_IDLE_MS: number = 800;
export const VOL_WARMUP_READY_MS: number = 650;
export const VOL_MAX_SYNC_RETRY_ATTEMPTS: number = 12;
/** 按需冷挂载尚未确认就绪时的校验轮询间隔（ms），缩短至 100ms 使扩展就绪后中段立即追平。 */
export const VOL_PANEL_COLD_RETRY_DELAY_MS: number = 100;
/** 扩展已确认就绪后的稳态校验轮询间隔（ms）。 */
export const VOL_PANEL_WARM_RETRY_DELAY_MS: number = 140;
/** 推齐脉冲保持时长（ms）：跨过至少 1 个 ArkUI 渲染帧，防止拖动中高频 onActionUpdate 同帧覆写吞掉 actual -> target 跳变。 */
export const VOL_PANEL_NUDGE_PULSE_MS: number = 24;
/** 触摸音量手势确认落地后的延迟卸载时长（ms）：兼顾紧邻二次微调与尽快归还物理音量键原生条。 */
export const VOL_PANEL_SYNCED_UNMOUNT_MS: number = 380;
/** 外接键盘连续音量按键确认落地后的延迟卸载时长（ms）：保活连按手感，停手后自动卸载归还物理键。 */
export const VOL_PANEL_KEYBOARD_SYNCED_UNMOUNT_MS: number = 900;
/** 同步校验尚未确认落地时的保底最大驻留卸载时长（ms），覆盖冷挂载扩展启动耗时并杜绝 `AVVolumePanel` 异常常驻泄漏。 */
export const VOL_PANEL_FALLBACK_UNMOUNT_MS: number = 1600;

export type VolumeSlideSensitivity = 'fine' | 'standard' | 'high' | 'fast';

export const VOLUME_SLIDE_SENSITIVITY_FINE: VolumeSlideSensitivity = 'fine';
export const VOLUME_SLIDE_SENSITIVITY_STANDARD: VolumeSlideSensitivity = 'standard';
export const VOLUME_SLIDE_SENSITIVITY_HIGH: VolumeSlideSensitivity = 'high';
export const VOLUME_SLIDE_SENSITIVITY_FAST: VolumeSlideSensitivity = 'fast';
export const VOLUME_SLIDE_SENSITIVITY_DEFAULT: VolumeSlideSensitivity = VOLUME_SLIDE_SENSITIVITY_STANDARD;

export const VOLUME_SLIDE_SENSITIVITY_MODES: VolumeSlideSensitivity[] = [
  VOLUME_SLIDE_SENSITIVITY_FINE,
  VOLUME_SLIDE_SENSITIVITY_STANDARD,
  VOLUME_SLIDE_SENSITIVITY_HIGH,
  VOLUME_SLIDE_SENSITIVITY_FAST
];

export function normalizeVolumeSlideSensitivity(raw: string | undefined): VolumeSlideSensitivity {
  if (raw === VOLUME_SLIDE_SENSITIVITY_FINE ||
    raw === VOLUME_SLIDE_SENSITIVITY_STANDARD ||
    raw === VOLUME_SLIDE_SENSITIVITY_HIGH ||
    raw === VOLUME_SLIDE_SENSITIVITY_FAST) {
    return raw;
  }
  return VOLUME_SLIDE_SENSITIVITY_DEFAULT;
}

export function volumeSlideSensitivityScale(raw: string | undefined): number {
  const mode: VolumeSlideSensitivity = normalizeVolumeSlideSensitivity(raw);
  if (mode === VOLUME_SLIDE_SENSITIVITY_FINE) {
    return 0.7;
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_HIGH) {
    return 1.5;
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_FAST) {
    return 2.0;
  }
  return 1.0;
}

export function volumeSlideSensitivityShortLabel(raw: string | undefined): string {
  const mode: VolumeSlideSensitivity = normalizeVolumeSlideSensitivity(raw);
  if (mode === VOLUME_SLIDE_SENSITIVITY_FINE) {
    return '精细 0.7x';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_HIGH) {
    return '灵敏 1.5x';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_FAST) {
    return '高灵敏 2.0x';
  }
  return '标准 1.0x';
}

export function volumeSlideSensitivityLabel(raw: string | undefined): string {
  const mode: VolumeSlideSensitivity = normalizeVolumeSlideSensitivity(raw);
  if (mode === VOLUME_SLIDE_SENSITIVITY_FINE) {
    return '精细（0.7x）';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_HIGH) {
    return '灵敏（1.5x）';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_FAST) {
    return '高灵敏（2.0x · 对齐按键）';
  }
  return '标准（默认 · 1.0x）';
}

export function volumeSlideSensitivityDesc(raw: string | undefined): string {
  const mode: VolumeSlideSensitivity = normalizeVolumeSlideSensitivity(raw);
  if (mode === VOLUME_SLIDE_SENSITIVITY_FINE) {
    return '缩小单次滑动变化幅度，适合夜间低音量精细微调';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_HIGH) {
    return '放大单次滑动调节幅度（约 1.5 倍），短距离轻滑即可明显增减音量';
  }
  if (mode === VOLUME_SLIDE_SENSITIVITY_FAST) {
    return '大幅提升滑动灵敏度（约 2 倍），轻滑即可获得接近实体音量键的调节幅度';
  }
  return '保持原有平滑阻尼，全屏竖滑约半屏可调满 0%~100%';
}

export function volumeSlideSensitivityToastText(raw: string | undefined): string {
  return '滑动调音灵敏度：' + volumeSlideSensitivityLabel(raw);
}

/**
 * 直播间无横向拖动进度场景下的待定方向阈值判定：
 * 仅明显偏横向滑动（|dx| > |dy| * 1.25）才延后判别，避免拇指自然弧线竖滑被误吞掉 14vp+ 起手位移或直接丢弃。
 */
export function playerShouldLivePanWaitPending(offsetX: number, offsetY: number): boolean {
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  return absX > absY * 1.25;
}

/**
 * 校验 `vol.warmReady` 定时兜底是否允许标记 `panelConfirmedReady`：
 * 鸿蒙 `AVVolumeExtension` 冷启动实测可达 ~500-900ms；若当前已有未追平的目标档位（confirmedSysVol !== targetSysVolStep），
 * 严禁在 650ms 定时器误判扩展已就绪，保持 100ms 加密重试直到真实收到系统确认。
 */
export function playerShouldConfirmVolPanelWarmTimer(confirmedSysVol: number, targetSysVolStep: number): boolean {
  return confirmedSysVol === targetSysVolStep;
}

/**
 * 判断拖动帧是否应立即向 `AVVolumePanel` 写入 `targetPanelLevel`：
 * 当 `runVerifyCheck` 正在执行 `actualSysVol -> targetSysVolStep` 推齐脉冲（24ms）时，
 * 跳过本帧面板写入，防止 120Hz `onActionUpdate` 在同一渲染帧内覆写 `actualSysVol` 导致 ArkUI 差分吞掉整次推齐。
 */
export function playerShouldPushPanelLevelNow(nudgePulseActive: boolean): boolean {
  return !nudgePulseActive;
}
/** 无极音量相对震感步距（2% 触发一次轻点，消除 15 级固定网格 6.67% 起手死区并自带 ±2% 对称防抖滞回）。 */
export const VOL_HAPTIC_STEP_RATIO: number = 0.02;
export const VOL_HAPTIC_STEP_EPS: number = 1e-6;
/** 0% / 100% 端点离边释放阈值（> 1.2% 才退出端点态，避免贴边微颤反复触发端点震感）。 */
export const VOL_HAPTIC_EDGE_RELEASE_DELTA: number = 0.012;
/** 非端点高频滑动震感最小间隔（ms），防止 120Hz 快滑轰炸 vibrator IPC 导致马达粘连或松手后补震延迟。 */
export const VOL_HAPTIC_MIN_INTERVAL_MS: number = 28;
/** 拖动过程中目标系统档位持续未获系统确认超过该时长时，不等停手/松手立即触发一次中段推齐。 */
export const VOL_PANEL_DRAG_LAG_NUDGE_MS: number = 110;

export type VolumeHapticEdge = -1 | 0 | 1;

export interface VolumeHapticEvalResult {
  shouldTick: boolean;
  nextRatio: number;
  nextEdge: VolumeHapticEdge;
  nextTickMs: number;
}

export interface SteplessVolumeTarget {
  clampedRatio: number;
  ceilStep: number;
  fineGain: number;
  hapticStep: number;
}

export interface VolPanelSyncCheckInput {
  mounted: boolean;
  sysVolReady: boolean;
  actualSysVol: number;
  targetSysVolStep: number;
  isDragging: boolean;
  panelConfirmedReady: boolean;
  attempts: number;
  maxAttempts: number;
  sinceLastUpdateMs: number;
  /** 可选：当前 targetSysVolStep 偏离 actualSysVol 已持续的时长（ms），用于连续滑动不中断时仍可在中段及时自愈推齐。 */
  pendingTargetAgeMs?: number;
}

export type VolumePanelSyncDecision = 'already_synced' | 'nudge_now' | 'retry_later' | 'stop';

export interface StreamVolumeEventInput {
  isDraggingVolume: boolean;
  updateUi: boolean;
  eventVolume: number;
  targetSysVolStep: number;
  nowMs: number;
  lastVolUpdateMs: number;
  recentCommitWindowMs?: number;
}

export type StreamVolumeEventAction = 'confirm_drag_step' | 'confirm_commit_step' | 'sync_external' | 'ignore_stale';

export interface VolPanelWarmPolicyInput {
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  popCommitted: boolean;
  enteringPip: boolean;
  openingInAppPip: boolean;
  exitingToMiniWindow: boolean;
  sysVolReady: boolean;
  verticalGestureMode: string;
  rightSlideVolume: boolean;
}

export interface PlayerDirectionShortcutInput {
  pageActive: boolean;
  pageDisposed: boolean;
  anySheetOpen: boolean;
  textInputFocused: boolean;
  bigImgOpen: boolean;
  audioPlayerSheetOpen: boolean;
}

export interface VolumeApplyOutcome {
  clampedRatio: number;
  useSystemPanel: boolean;
  targetPanelLevel: number;
  applyPlayerGain: boolean;
  playerGain: number;
  triggerHaptic: boolean;
  needsColdSyncRetry: boolean;
  /** 系统面板已挂载且尚未确认就绪或实测档位滞后于目标档位时为 true，用于保底拖动中及时自愈推齐。 */
  needsSyncVerify: boolean;
}

export interface VolumeStreamOutcome {
  action: StreamVolumeEventAction;
  syncPanelLevel: boolean;
  panelLevel: number;
  applyPlayerGain: boolean;
  playerGain: number;
  /** 系统音量已追平目标档位或已被外部接管，可立即取消在途校验定时器，零额外开销。 */
  clearSyncRetry: boolean;
}

export interface VolumeVerifyOutcome {
  decision: VolumePanelSyncDecision;
  actualSysVol: number;
  targetStep: number;
  applyPlayerGain: boolean;
  playerGain: number;
}

/** 计算音量滑动手势满行程（0% -> 100% 所需竖直位移 vp），支持用户按灵敏度档位等比缩放（默认 'standard' 保持原值不变）。 */
export function playerComputeVolumeDragSpan(
  stageH: number,
  isFullscreen: boolean,
  sensitivity?: string
): number {
  const safeH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 220;
  const baseSpan: number = isFullscreen
    ? Math.max(170, Math.min(250, safeH * 0.54))
    : Math.max(132, Math.min(190, safeH * 0.72));
  const scale: number = volumeSlideSensitivityScale(sensitivity);
  return scale === 1.0 ? baseSpan : (baseSpan / scale);
}

/** 将系统音量整数档位归一化到 [0, 1] 比例。 */
export function playerSysVolToRatio(step: number, sysVolMin: number, sysVolMax: number): number {
  const span: number = Math.max(1, sysVolMax - sysVolMin);
  const clamped: number = Math.max(sysVolMin, Math.min(sysVolMax, step));
  return Math.max(0.0, Math.min(1.0, (clamped - sysVolMin) / span));
}

/**
 * 按「当前真实已生效的系统音量档位 actualSysVol」计算播放器流内精细增益：
 * - 热态稳态（actual === ceilStep）：精确补足档位间无级过渡；
 * - 上滑且系统档位尚未跟上（actual < ceilStep）：封顶 1.0，严禁反向压低流增益造成「越滑越小声 / 锯齿回落」；
 * - 下滑且系统档位尚未跟上（actual > ceilStep）：立即按 continuousLevel / actualUnits 线性衰减，手感零等待。
 */
export function playerComputeFineGainForActualStep(
  ratio: number,
  actualSysVol: number,
  sysVolMin: number,
  sysVolMax: number
): number {
  const clampedRatio: number = Math.max(0.0, Math.min(1.0, ratio));
  if (clampedRatio <= VOL_MUTE_RATIO_EPS) {
    return 0.0;
  }
  const span: number = Math.max(1, sysVolMax - sysVolMin);
  const continuousLevel: number = clampedRatio * span;
  const clampedActual: number = Math.max(sysVolMin, Math.min(sysVolMax, actualSysVol));
  const actualUnits: number = clampedActual - sysVolMin;
  if (actualUnits <= 0) {
    return 1.0;
  }
  return Math.max(VOL_MIN_ACTIVE_FINE_GAIN, Math.min(1.0, continuousLevel / actualUnits));
}

/** 计算无级音量调节的目标系统档位、流内精细增益与刻度震感步号。 */
export function playerComputeSteplessVolumeTarget(
  ratio: number,
  sysVolMin: number,
  sysVolMax: number,
  actualSysVol: number
): SteplessVolumeTarget {
  const clampedRatio: number = Math.max(0.0, Math.min(1.0, ratio));
  const span: number = Math.max(1, sysVolMax - sysVolMin);
  const continuousLevel: number = clampedRatio * span;
  if (clampedRatio <= VOL_MUTE_RATIO_EPS) {
    return {
      clampedRatio,
      ceilStep: sysVolMin,
      fineGain: 0.0,
      hapticStep: -1
    };
  }
  const ceilStep: number = Math.min(sysVolMax, Math.max(sysVolMin + 1, sysVolMin + Math.ceil(continuousLevel)));
  const fineGain: number = playerComputeFineGainForActualStep(clampedRatio, actualSysVol, sysVolMin, sysVolMax);
  const hapticStep: number = clampedRatio >= VOL_MAX_RATIO_EPS ? span + 1 : Math.round(continuousLevel);
  return {
    clampedRatio,
    ceilStep,
    fineGain,
    hapticStep
  };
}

/** 判断流内精细增益变化是否值得下发到 AVPlayer，过滤极微抖动同时保底 0 / 1 端点精确必达。 */
export function playerShouldApplyFineGain(nextGain: number, lastGain: number): boolean {
  return Math.abs(nextGain - lastGain) >= VOL_FINE_GAIN_EPS ||
    (nextGain === 0 && lastGain !== 0) ||
    (nextGain === 1 && lastGain !== 1);
}

/** 将音量比例归类为静音端点 (-1)、中间区 (0) 或满音量端点 (1)。 */
export function playerResolveVolumeHapticEdge(ratio: number): VolumeHapticEdge {
  const safe: number = Number.isFinite(ratio) ? ratio : 0.5;
  const clamped: number = Math.max(0.0, Math.min(1.0, safe));
  if (clamped <= VOL_MUTE_RATIO_EPS) {
    return -1;
  }
  if (clamped >= VOL_MAX_RATIO_EPS) {
    return 1;
  }
  return 0;
}

/**
 * 无极音量相对刻度触感纯判定（播放页与直播间共用）：
 * - 以本次起手 / 上次震动位置为锚点，正反向每变化 >= 2% 立即触发 1 次轻点，彻底消除 15 级固定网格 6.67% 死区，小幅微调丝滑跟手；
 * - 锚点跟随触发帧即时追平，自带 ±2% 对称滞回防手指微颤连震；
 * - 非端点快滑按 28ms 最小间隔节流，杜绝 120Hz 高频调用 vibrator IPC 导致马达粘连与松手后延迟补震；
 * - 抵达 0% / 100% 端点豁免步距与节流即刻给 1 次端点确认，贴边续拖与贴边微颤（< 1.2%）零连震。
 */
export function playerEvalVolumeHaptic(
  ratio: number,
  lastRatio: number,
  lastEdge: VolumeHapticEdge,
  lastTickMs: number,
  nowMs: number,
  allowHaptics: boolean
): VolumeHapticEvalResult {
  const safeLast: number = Number.isFinite(lastRatio) ? Math.max(0.0, Math.min(1.0, lastRatio)) : 0.5;
  const safeRatio: number = Number.isFinite(ratio) ? ratio : safeLast;
  const clamped: number = Math.max(0.0, Math.min(1.0, safeRatio));
  const safeNow: number = Number.isFinite(nowMs) ? nowMs : 0;
  const edge: VolumeHapticEdge = playerResolveVolumeHapticEdge(clamped);

  if (edge !== 0) {
    const edgeRatio: number = edge < 0 ? 0.0 : 1.0;
    if (edge !== lastEdge) {
      return {
        shouldTick: allowHaptics,
        nextRatio: edgeRatio,
        nextEdge: edge,
        nextTickMs: allowHaptics ? safeNow : lastTickMs
      };
    }
    return {
      shouldTick: false,
      nextRatio: edgeRatio,
      nextEdge: edge,
      nextTickMs: lastTickMs
    };
  }

  let effectiveEdge: VolumeHapticEdge = lastEdge;
  if (lastEdge < 0 && clamped >= VOL_HAPTIC_EDGE_RELEASE_DELTA) {
    effectiveEdge = 0;
  } else if (lastEdge > 0 && clamped <= 1.0 - VOL_HAPTIC_EDGE_RELEASE_DELTA) {
    effectiveEdge = 0;
  }

  if (Math.abs(clamped - safeLast) + VOL_HAPTIC_STEP_EPS < VOL_HAPTIC_STEP_RATIO) {
    return {
      shouldTick: false,
      nextRatio: safeLast,
      nextEdge: effectiveEdge,
      nextTickMs: lastTickMs
    };
  }

  if (!allowHaptics) {
    return {
      shouldTick: false,
      nextRatio: clamped,
      nextEdge: effectiveEdge,
      nextTickMs: lastTickMs
    };
  }

  if (lastTickMs >= 0 && safeNow >= lastTickMs && (safeNow - lastTickMs) < VOL_HAPTIC_MIN_INTERVAL_MS) {
    return {
      shouldTick: false,
      nextRatio: safeLast,
      nextEdge: effectiveEdge,
      nextTickMs: lastTickMs
    };
  }

  return {
    shouldTick: true,
    nextRatio: clamped,
    nextEdge: effectiveEdge,
    nextTickMs: safeNow
  };
}

/** 播放页与直播间共用的无极音量触感跟踪器（零 SDK 依赖，统一 begin / update / reset 契约）。 */
export class VolumeHapticTracker {
  private lastRatio: number = 0.5;
  private lastEdge: VolumeHapticEdge = 0;
  private lastTickMs: number = -1;
  private active: boolean = false;

  begin(startRatio: number): void {
    const safe: number = Number.isFinite(startRatio) ? startRatio : 0.5;
    const clamped: number = Math.max(0.0, Math.min(1.0, safe));
    this.lastRatio = clamped;
    this.lastEdge = playerResolveVolumeHapticEdge(clamped);
    this.lastTickMs = -1;
    this.active = true;
  }

  update(ratio: number, nowMs: number, allowHaptics: boolean): boolean {
    if (!this.active) {
      this.begin(ratio);
      return false;
    }
    const res: VolumeHapticEvalResult = playerEvalVolumeHaptic(
      ratio,
      this.lastRatio,
      this.lastEdge,
      this.lastTickMs,
      nowMs,
      allowHaptics
    );
    this.lastRatio = res.nextRatio;
    this.lastEdge = res.nextEdge;
    this.lastTickMs = res.nextTickMs;
    return res.shouldTick;
  }

  reset(): void {
    this.lastRatio = 0.5;
    this.lastEdge = 0;
    this.lastTickMs = -1;
    this.active = false;
  }

  getLastRatio(): number {
    return this.lastRatio;
  }

  getLastEdge(): VolumeHapticEdge {
    return this.lastEdge;
  }
}

/**
 * 决策 AVVolumePanel 系统音量同步校验动作：
 * - 旧逻辑只要手指还在滑动（sinceLastUpdateMs < 110）就一律跳过推齐，导致冷挂载窗口或跨进程偶发丢包后只能等松手才跳变；
 * - 新逻辑在冷挂载尚未确认就绪（!panelConfirmedReady）、手指停顿 >= 80ms，或连续滑动期间目标档位滞后未确认已持续 >= 110ms 时，
 *   立即在拖动过程中触发推齐。
 */
export function playerResolveVolPanelSyncDecision(input: VolPanelSyncCheckInput): VolumePanelSyncDecision {
  if (!input.mounted || !input.sysVolReady) {
    return 'stop';
  }
  if (input.actualSysVol === input.targetSysVolStep) {
    return 'already_synced';
  }
  if (input.attempts >= input.maxAttempts) {
    return 'stop';
  }
  if (input.isDragging) {
    const pendingAge: number = input.pendingTargetAgeMs !== undefined && Number.isFinite(input.pendingTargetAgeMs)
      ? input.pendingTargetAgeMs
      : 0;
    if (!input.panelConfirmedReady || input.sinceLastUpdateMs >= 80 || pendingAge >= VOL_PANEL_DRAG_LAG_NUDGE_MS) {
      return 'nudge_now';
    }
    return 'retry_later';
  }
  return 'nudge_now';
}

/**
 * 仲裁系统 streamVolumeChange 回调归属，保证常驻热挂载期间同时兼顾：
 * 1. 拖动中实时确认新档位并重算单调 fineGain；
 * 2. 物理音量键 / 控制中心（updateUi === true）即时接管并复位流增益；
 * 3. 刚松手 / 键盘调节的自发落地确认；
 * 4. 忽略快速甩滑遗留的中间在途旧档位，不覆写最终目标。
 */
export function playerResolveStreamVolumeAction(input: StreamVolumeEventInput): StreamVolumeEventAction {
  if (input.isDraggingVolume) {
    return 'confirm_drag_step';
  }
  if (input.updateUi) {
    return 'sync_external';
  }
  if (input.eventVolume === input.targetSysVolStep) {
    return 'confirm_commit_step';
  }
  const windowMs: number = input.recentCommitWindowMs !== undefined && input.recentCommitWindowMs > 0
    ? input.recentCommitWindowMs
    : VOL_EXTERNAL_SYNC_IDLE_MS;
  if (input.nowMs - input.lastVolUpdateMs > windowMs) {
    return 'sync_external';
  }
  return 'ignore_stale';
}

/** 是否允许当前前台可见的播放页挂载 AVVolumePanel（不含手势开关限制，供键盘快捷键按需使用）。 */
export function playerCanMountVolPanelNow(input: VolPanelWarmPolicyInput): boolean {
  return !input.pageDisposed &&
    input.pageActive &&
    !input.appBackgrounded &&
    !input.popCommitted &&
    !input.enteringPip &&
    !input.openingInAppPip &&
    !input.exitingToMiniWindow &&
    input.sysVolReady;
}

/**
 * 是否应在当前播放页前台空闲期间保持 `AVVolumePanel` 常驻挂载：
 * 鸿蒙运行期实证表明，挂载带离屏坐标 `position: { x: -1, y: -1 }` 的 `AVVolumePanel` 时，
 * 系统 `AVVolumeExtension` 会持续订阅物理 `KEYCODE_VOLUME_UP/DOWN` 并以 `updateUi=0` 下发，
 * 导致手机按侧边音量键时声音变化但系统原生音量条（`SCBVolumePanel`）完全不出现；
 * 而动态切换 `volumeParameter` 同样会触发 `UIExtensionComponent` 销毁重建。
 * 因此空闲态必须返回 `false`（绝不常驻挂着 `AVVolumePanel`），仅在手势/键盘调节期间按需挂载并在同步落地后迅速卸载。
 */
export function playerShouldKeepVolPanelWarm(_input: VolPanelWarmPolicyInput): boolean {
  return false;
}

/** 决策手势/键盘调音量结束后的 `AVVolumePanel` 卸载延迟（ms）。 */
export function playerResolveVolPanelPostSessionUnmountMs(synced: boolean, isKeyboardSession: boolean): number {
  if (!synced) {
    return VOL_PANEL_FALLBACK_UNMOUNT_MS;
  }
  return isKeyboardSession ? VOL_PANEL_KEYBOARD_SYNCED_UNMOUNT_MS : VOL_PANEL_SYNCED_UNMOUNT_MS;
}

/** 决策 `AVVolumePanel` 同步校验的下一次轮询间隔（ms）：冷挂载未确认期加密至 100ms 加速中段追平。 */
export function playerResolveVolPanelVerifyRetryMs(panelConfirmedReady: boolean): number {
  return panelConfirmedReady ? VOL_PANEL_WARM_RETRY_DELAY_MS : VOL_PANEL_COLD_RETRY_DELAY_MS;
}

/**
 * 播放页无修饰键方向键（← / ↑ / ↓）锚点挂载判定：
 * 全屏与非全屏（含平板/折叠屏横屏分栏、多窗与竖屏）统一开放音量与快退快捷控制，
 * 仅在离页、任意半模态/浮层展开、内联输入框获焦、大图查看或全屏音频覆盖层打开时自动卸载让出按键。
 */
export function playerCanMountPlayerDirectionShortcuts(input: PlayerDirectionShortcutInput): boolean {
  return input.pageActive &&
    !input.pageDisposed &&
    !input.anySheetOpen &&
    !input.textInputFocused &&
    !input.bigImgOpen &&
    !input.audioPlayerSheetOpen;
}

/**
 * 播放页无级音量纯状态机（零 SDK 依赖）：
 * 统一托管系统音量范围、实测已生效档位、冷热挂载就绪态、流内精细增益与防抖震感刻度。
 */
export class PlayerVolumeState {
  volumeVal: number = 1.0;
  volContinuousRatio: number = 0.5;
  volStartRatio: number = 0.5;
  volPanStartOffsetY: number = 0;
  lastAppliedSysStep: number = -1;
  targetSysVolStep: number = 7;
  confirmedSysVol: number = 7;
  lastFineVolGain: number = 1.0;
  hasSteplessVol: boolean = false;
  lastVolUpdateMs: number = 0;
  targetStepDirtySinceMs: number = 0;
  volSyncRetryAttempts: number = 0;
  panelConfirmedReady: boolean = false;
  volLastHapticStep: number = -1;
  private readonly hapticTracker: VolumeHapticTracker = new VolumeHapticTracker();
  sysVolMin: number = 0;
  sysVolMax: number = 15;
  sysVolReady: boolean = false;

  clampStep(step: number): number {
    return Math.max(this.sysVolMin, Math.min(this.sysVolMax, step));
  }

  currentRatio(): number {
    const raw: number = (this.hasSteplessVol || this.sysVolReady) ? this.volContinuousRatio : this.volumeVal;
    return Number.isFinite(raw) ? Math.max(0.0, Math.min(1.0, raw)) : 0.5;
  }

  initSystem(minStep: number, maxStep: number, currentStep: number): number {
    this.sysVolMin = minStep;
    this.sysVolMax = Math.max(minStep + 1, maxStep);
    const clamped: number = this.clampStep(currentStep);
    this.confirmedSysVol = clamped;
    this.targetSysVolStep = clamped;
    this.lastAppliedSysStep = clamped;
    this.targetStepDirtySinceMs = 0;
    this.volContinuousRatio = playerSysVolToRatio(clamped, this.sysVolMin, this.sysVolMax);
    this.hasSteplessVol = false;
    this.sysVolReady = true;
    return clamped;
  }

  syncExternal(nextStep: number): number {
    const clamped: number = this.clampStep(nextStep);
    this.confirmedSysVol = clamped;
    this.targetSysVolStep = clamped;
    this.lastAppliedSysStep = clamped;
    this.targetStepDirtySinceMs = 0;
    this.volContinuousRatio = playerSysVolToRatio(clamped, this.sysVolMin, this.sysVolMax);
    this.hasSteplessVol = false;
    this.volumeVal = 1.0;
    this.lastFineVolGain = 1.0;
    return clamped;
  }

  reconcileFreshStep(freshStep: number): boolean {
    const clamped: number = this.clampStep(freshStep);
    this.confirmedSysVol = clamped;
    if (!this.hasSteplessVol || clamped !== this.lastAppliedSysStep) {
      this.volContinuousRatio = playerSysVolToRatio(clamped, this.sysVolMin, this.sysVolMax);
      this.lastAppliedSysStep = clamped;
      this.targetSysVolStep = clamped;
      this.targetStepDirtySinceMs = 0;
      this.hasSteplessVol = false;
      return true;
    }
    return false;
  }

  /**
   * 键盘调节前对齐最新系统音量档位：
   * - 尚未进入无极态或已超过自发提交保护窗（800ms）且系统档位发生外部漂移时，按真实系统档位对齐；
   * - 连续按键（或冷挂载 IPC 在途）位于保护窗内时，仅刷新实测 confirmedSysVol，保留连续目标进度防连按回弹；
   * - 若用户期间按了物理音量键，streamVolumeChange(updateUi=true) 会即时走 syncExternal 清空 hasSteplessVol，不受保护窗延迟。
   */
  prepareKeyboardStep(
    freshStep: number,
    nowMs: number,
    recentCommitWindowMs: number = VOL_EXTERNAL_SYNC_IDLE_MS
  ): boolean {
    if (!this.sysVolReady) {
      return false;
    }
    const clamped: number = this.clampStep(freshStep);
    this.confirmedSysVol = clamped;
    if (!this.hasSteplessVol) {
      this.volContinuousRatio = playerSysVolToRatio(clamped, this.sysVolMin, this.sysVolMax);
      this.lastAppliedSysStep = clamped;
      this.targetSysVolStep = clamped;
      this.targetStepDirtySinceMs = 0;
      return true;
    }
    if (clamped === this.lastAppliedSysStep) {
      return false;
    }
    const windowMs: number = recentCommitWindowMs > 0 ? recentCommitWindowMs : VOL_EXTERNAL_SYNC_IDLE_MS;
    if (this.lastVolUpdateMs > 0 && nowMs >= this.lastVolUpdateMs && (nowMs - this.lastVolUpdateMs) <= windowMs) {
      return false;
    }
    this.volContinuousRatio = playerSysVolToRatio(clamped, this.sysVolMin, this.sysVolMax);
    this.lastAppliedSysStep = clamped;
    this.targetSysVolStep = clamped;
    this.targetStepDirtySinceMs = 0;
    this.hasSteplessVol = false;
    return true;
  }

  beginGesture(freshSysStep: number, offsetY: number): number {
    this.volPanStartOffsetY = offsetY;
    this.targetStepDirtySinceMs = 0;
    if (this.sysVolReady) {
      const clamped: number = this.clampStep(freshSysStep);
      const span: number = Math.max(1, this.sysVolMax - this.sysVolMin);
      this.reconcileFreshStep(clamped);
      this.volStartRatio = this.volContinuousRatio;
      this.hapticTracker.begin(this.volStartRatio);
      this.volLastHapticStep = playerResolveVolumeHapticEdge(this.volStartRatio) < 0
        ? -1
        : (playerResolveVolumeHapticEdge(this.volStartRatio) > 0 ? span + 1 : Math.round(this.volStartRatio * span));
      return clamped;
    }
    const clampedFallback: number = Math.max(0.0, Math.min(1.0, this.volumeVal));
    this.volStartRatio = clampedFallback;
    this.volContinuousRatio = clampedFallback;
    this.hapticTracker.begin(clampedFallback);
    this.volLastHapticStep = playerResolveVolumeHapticEdge(clampedFallback) < 0
      ? -1
      : (playerResolveVolumeHapticEdge(clampedFallback) > 0 ? 11 : Math.floor(clampedFallback * 10));
    return this.targetSysVolStep;
  }

  resetGestureHaptics(): void {
    this.hapticTracker.reset();
    this.volLastHapticStep = -1;
  }

  reanchorGesture(nextAnchorRatio: number, nextAnchorOffsetY: number): void {
    const safeRatio: number = Number.isFinite(nextAnchorRatio)
      ? Math.max(0.0, Math.min(1.0, nextAnchorRatio))
      : 0.0;
    this.volStartRatio = safeRatio;
    if (Number.isFinite(nextAnchorOffsetY)) {
      this.volPanStartOffsetY = nextAnchorOffsetY;
    }
  }

  applyRatio(ratio: number, nowMs: number, allowHaptics: boolean, panelMounted: boolean): VolumeApplyOutcome {
    const clampedRatio: number = Math.max(0.0, Math.min(1.0, ratio));
    this.volContinuousRatio = clampedRatio;
    this.hasSteplessVol = true;
    this.lastVolUpdateMs = nowMs;
    const triggerHaptic: boolean = this.hapticTracker.update(clampedRatio, nowMs, allowHaptics);

    if (this.sysVolReady) {
      const target: SteplessVolumeTarget = playerComputeSteplessVolumeTarget(
        clampedRatio,
        this.sysVolMin,
        this.sysVolMax,
        this.confirmedSysVol
      );
      const shouldApplyGain: boolean = playerShouldApplyFineGain(target.fineGain, this.lastFineVolGain);
      if (shouldApplyGain) {
        this.lastFineVolGain = target.fineGain;
        this.volumeVal = target.fineGain;
      }
      this.targetSysVolStep = target.ceilStep;
      this.lastAppliedSysStep = target.ceilStep;
      if (this.confirmedSysVol === target.ceilStep) {
        this.targetStepDirtySinceMs = 0;
      } else if (this.targetStepDirtySinceMs <= 0) {
        this.targetStepDirtySinceMs = nowMs;
      }
      if (triggerHaptic) {
        this.volLastHapticStep = target.hapticStep;
      }
      const needsColdSyncRetry: boolean = !this.panelConfirmedReady && panelMounted;
      const needsSyncVerify: boolean = panelMounted && (needsColdSyncRetry || this.confirmedSysVol !== target.ceilStep);
      return {
        clampedRatio,
        useSystemPanel: true,
        targetPanelLevel: target.ceilStep,
        applyPlayerGain: shouldApplyGain,
        playerGain: target.fineGain,
        triggerHaptic,
        needsColdSyncRetry,
        needsSyncVerify
      };
    }

    this.volumeVal = clampedRatio;
    this.lastFineVolGain = clampedRatio;
    if (triggerHaptic) {
      this.volLastHapticStep = clampedRatio <= VOL_MUTE_RATIO_EPS
        ? -1
        : (clampedRatio >= VOL_MAX_RATIO_EPS ? 11 : Math.floor(clampedRatio * 10));
    }
    return {
      clampedRatio,
      useSystemPanel: false,
      targetPanelLevel: this.targetSysVolStep,
      applyPlayerGain: true,
      playerGain: clampedRatio,
      triggerHaptic,
      needsColdSyncRetry: false,
      needsSyncVerify: false
    };
  }

  handleStreamEvent(eventVolume: number, updateUi: boolean, isDraggingVolume: boolean, nowMs: number): VolumeStreamOutcome {
    const nextSys: number = this.clampStep(eventVolume);
    const action: StreamVolumeEventAction = playerResolveStreamVolumeAction({
      isDraggingVolume,
      updateUi,
      eventVolume: nextSys,
      targetSysVolStep: this.targetSysVolStep,
      nowMs,
      lastVolUpdateMs: this.lastVolUpdateMs
    });
    if (action === 'confirm_drag_step' || action === 'confirm_commit_step') {
      this.confirmedSysVol = nextSys;
      this.panelConfirmedReady = true;
      const syncedNow: boolean = nextSys === this.targetSysVolStep;
      if (syncedNow) {
        this.targetStepDirtySinceMs = 0;
      }
      if (action === 'confirm_drag_step' || this.hasSteplessVol) {
        const nextGain: number = playerComputeFineGainForActualStep(
          this.volContinuousRatio,
          nextSys,
          this.sysVolMin,
          this.sysVolMax
        );
        const shouldApplyGain: boolean = playerShouldApplyFineGain(nextGain, this.lastFineVolGain);
        if (shouldApplyGain) {
          this.lastFineVolGain = nextGain;
          this.volumeVal = nextGain;
        }
        return {
          action,
          syncPanelLevel: false,
          panelLevel: nextSys,
          applyPlayerGain: shouldApplyGain,
          playerGain: nextGain,
          clearSyncRetry: syncedNow
        };
      }
      return {
        action,
        syncPanelLevel: false,
        panelLevel: nextSys,
        applyPlayerGain: false,
        playerGain: this.lastFineVolGain,
        clearSyncRetry: syncedNow
      };
    }
    if (action === 'sync_external') {
      const synced: number = this.syncExternal(nextSys);
      return {
        action,
        syncPanelLevel: true,
        panelLevel: synced,
        applyPlayerGain: true,
        playerGain: 1.0,
        clearSyncRetry: true
      };
    }
    this.confirmedSysVol = nextSys;
    return {
      action,
      syncPanelLevel: false,
      panelLevel: nextSys,
      applyPlayerGain: false,
      playerGain: this.lastFineVolGain,
      clearSyncRetry: false
    };
  }

  evaluateVerifyCheck(
    mounted: boolean,
    actualSysVol: number,
    isDragging: boolean,
    nowMs: number,
    maxAttempts: number = VOL_MAX_SYNC_RETRY_ATTEMPTS
  ): VolumeVerifyOutcome {
    const clampedActual: number = this.clampStep(actualSysVol);
    this.confirmedSysVol = clampedActual;
    const pendingTargetAgeMs: number = (this.targetStepDirtySinceMs > 0 && nowMs >= this.targetStepDirtySinceMs)
      ? (nowMs - this.targetStepDirtySinceMs)
      : 0;
    const decision: VolumePanelSyncDecision = playerResolveVolPanelSyncDecision({
      mounted,
      sysVolReady: this.sysVolReady,
      actualSysVol: clampedActual,
      targetSysVolStep: this.targetSysVolStep,
      isDragging,
      panelConfirmedReady: this.panelConfirmedReady,
      attempts: this.volSyncRetryAttempts,
      maxAttempts,
      sinceLastUpdateMs: nowMs - this.lastVolUpdateMs,
      pendingTargetAgeMs
    });
    if (decision === 'already_synced') {
      this.panelConfirmedReady = true;
      this.targetStepDirtySinceMs = 0;
      if (this.hasSteplessVol) {
        const nextGain: number = playerComputeFineGainForActualStep(
          this.volContinuousRatio,
          clampedActual,
          this.sysVolMin,
          this.sysVolMax
        );
        const shouldApplyGain: boolean = playerShouldApplyFineGain(nextGain, this.lastFineVolGain);
        if (shouldApplyGain) {
          this.lastFineVolGain = nextGain;
          this.volumeVal = nextGain;
        }
        return {
          decision,
          actualSysVol: clampedActual,
          targetStep: this.targetSysVolStep,
          applyPlayerGain: shouldApplyGain,
          playerGain: nextGain
        };
      }
    }
    return {
      decision,
      actualSysVol: clampedActual,
      targetStep: this.targetSysVolStep,
      applyPlayerGain: false,
      playerGain: this.lastFineVolGain
    };
  }
}
