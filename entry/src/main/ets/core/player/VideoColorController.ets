import vrRender, { VpeProbeState, VrSessionHandle } from 'libvr_render.so';
import { DiagLog } from '../../common/DiagLog';
import { SafeArea } from '../../common/SafeArea';
import { AvPlayerController } from './AvPlayerController';
import {
  AI_HDR_PROBE_TIER_COMPAT_FALLBACK,
  AI_HDR_PROBE_TIER_EXACT,
  AI_HDR_PROBE_TIER_UNSUPPORTED,
  ColorHdrKind,
  ColorSurfaceKind,
  extractDisplayColorSpaceLabels,
  formatSdrColorApplyToast,
  formatSdrColorFallbackToast,
  hasAnySdrColorHardwareSupport,
  hasDisplayBt2020ColorSpace,
  isNativeSystemAiHdrConfirmedReady,
  isPlaceholderVideoDimensions,
  isSdrColorModeSelectable,
  isVpeResolutionEligible,
  isVpeResolutionTooLarge,
  isVpeResolutionTooSmall,
  NativeHdrBoostDecisionInput,
  normalizeSdrFullColorMode,
  PureColorPlan,
  pureColorPlanEqual,
  resolveAiHdrHardwareSupport,
  resolveAiHdrProbeTier,
  resolveNativeHdrBoostActive,
  resolvePureColorPlan,
  resolveScopedSdrColorMode,
  shouldDeferAiHdrProbe,
  resolveSystemAiHdrProbeUpdate,
  resolveSystemAiHdrPushUpdate,
  resolveVpeHardwareSupport,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_AI_HDR_INACTIVE,
  SDR_FULL_COLOR_MODES,
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_VPE_BT2020,
  SdrColorCapabilities,
  SdrColorStatusTone,
  sdrColorAiHdrProbeStatusText,
  sdrColorModeUnavailableReason,
  sdrColorOptionBadge,
  sdrColorSysAiHdrStatusText,
  sdrColorVpeProbeStatusText,
  sdrFullColorSettingsValueText,
  sdrFullColorShortLabel,
  sdrFullColorStatusHint,
  sdrFullColorToolboxExplainNote,
  sdrFullColorToolboxHintTone,
  sdrFullColorToolboxStatusHint,
  shouldBypassVideoStageBlurForHdr,
  shouldProbeSystemAiHdr,
  shouldShowPlayerToolboxSdrColor,
  SystemAiHdrStatusUpdate,
  VPE_PROBE_TIER_ENGINE_FALLBACK,
  VPE_PROBE_TIER_EXACT,
  VPE_PROBE_TIER_UNSUPPORTED,
  VPE_SDR2HDR_MAX_EDGE,
  VPE_SDR2HDR_MIN_EDGE
} from './VideoColorRules';

export {
  AI_HDR_PROBE_TIER_COMPAT_FALLBACK,
  AI_HDR_PROBE_TIER_EXACT,
  AI_HDR_PROBE_TIER_UNSUPPORTED,
  ColorHdrKind,
  ColorSurfaceKind,
  extractDisplayColorSpaceLabels,
  formatSdrColorApplyToast,
  formatSdrColorFallbackToast,
  hasAnySdrColorHardwareSupport,
  hasDisplayBt2020ColorSpace,
  isNativeSystemAiHdrConfirmedReady,
  isPlaceholderVideoDimensions,
  isSdrColorModeSelectable,
  isVpeResolutionEligible,
  isVpeResolutionTooLarge,
  isVpeResolutionTooSmall,
  NativeHdrBoostDecisionInput,
  normalizeSdrFullColorMode,
  PureColorPlan,
  pureColorPlanEqual,
  resolveAiHdrHardwareSupport,
  resolveAiHdrProbeTier,
  resolveNativeHdrBoostActive,
  resolvePureColorPlan,
  resolveScopedSdrColorMode,
  shouldDeferAiHdrProbe,
  resolveSystemAiHdrProbeUpdate,
  resolveSystemAiHdrPushUpdate,
  resolveVpeHardwareSupport,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_AI_HDR_INACTIVE,
  SDR_FULL_COLOR_MODES,
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_VPE_BT2020,
  SdrColorCapabilities,
  SdrColorStatusTone,
  sdrColorAiHdrProbeStatusText,
  sdrColorModeUnavailableReason,
  sdrColorOptionBadge,
  sdrColorSysAiHdrStatusText,
  sdrColorVpeProbeStatusText,
  sdrFullColorSettingsValueText,
  sdrFullColorShortLabel,
  sdrFullColorStatusHint,
  sdrFullColorToolboxExplainNote,
  sdrFullColorToolboxHintTone,
  sdrFullColorToolboxStatusHint,
  shouldBypassVideoStageBlurForHdr,
  shouldProbeSystemAiHdr,
  shouldShowPlayerToolboxSdrColor,
  SystemAiHdrStatusUpdate,
  VPE_PROBE_TIER_ENGINE_FALLBACK,
  VPE_PROBE_TIER_EXACT,
  VPE_PROBE_TIER_UNSUPPORTED,
  VPE_SDR2HDR_MAX_EDGE,
  VPE_SDR2HDR_MIN_EDGE
} from './VideoColorRules';

/**
 * 将视频自绘制 XComponent(SURFACE) 显式标记为不透明图层（HarmonyOS API 22+ `setXComponentSurfaceConfig({ isOpaque: true })`）：
 * - 配合 XComponent 自身 `.backgroundColor('#000000')`，在 HDR 播放关闭 SolidLayer 向上溯源时同时满足
 *   `RSUniHwcVisitor::IsSurfaceOpaque()` 与 `ProcessSolidLayerDisabled()` 纯黑不透明放行条件，
 *   防止触发 `DISABLED_BY_BACKGROUND_ALPHA` 导致 4K/60fps HDR 视频退出 HWC 回退 GPU 合成。
 */
export function applyOpaqueVideoSurfaceConfig(ctrl: XComponentController): void {
  try {
    ctrl.setXComponentSurfaceConfig({ isOpaque: true });
  } catch (_e) {
  }
}

const NATIVE_COLOR_MODE_VPE: number = 1;

export interface EffectiveColorPlan {
  surfaceKind: ColorSurfaceKind;
  hdrBrightness: number;
  hdrType: HdrType;
  wantWideGamut: boolean;
  effectiveMode: string; // 实际通道或 AI-HDR 待定、未激活状态
}

export function createDefaultColorPlan(): EffectiveColorPlan {
  return {
    surfaceKind: 'direct',
    hdrBrightness: 0.0,
    hdrType: HdrType.DEFAULT,
    wantWideGamut: false,
    effectiveMode: SDR_FULL_COLOR_OFF
  };
}

export function colorPlanEqual(a: EffectiveColorPlan, b: EffectiveColorPlan): boolean {
  return a.surfaceKind === b.surfaceKind &&
    a.hdrBrightness === b.hdrBrightness &&
    a.hdrType === b.hdrType &&
    a.wantWideGamut === b.wantWideGamut &&
    a.effectiveMode === b.effectiveMode;
}

export interface ColorStageSyncInput {
  rawMode: string;
  nativeHdrActive: boolean;
  vrActive: boolean;
  audioOnly: boolean;
  videoW: number;
  videoH: number;
  directSurfaceId: string;
  avCtrl: AvPlayerController | null;
  teardownStandbyPipOnNonDirect?: boolean;
}

export interface ColorStageSyncOutcome {
  plan: EffectiveColorPlan;
  planChanged: boolean;
  surfaceKindChanged: boolean;
}

let cachedVpeProbeChecked: boolean = false;
let cachedVpeProbeState: VpeProbeState = {
  tier: VPE_PROBE_TIER_UNSUPPORTED,
  envOk: false,
  exactSdr2Hdr: false,
  baseCsc: false,
  cscCreate: false
};

function readNativeVpeProbeState(forceRefresh: boolean = false): VpeProbeState {
  if (cachedVpeProbeChecked && !forceRefresh) {
    return cachedVpeProbeState;
  }
  let state: VpeProbeState = {
    tier: VPE_PROBE_TIER_UNSUPPORTED,
    envOk: false,
    exactSdr2Hdr: false,
    baseCsc: false,
    cscCreate: false
  };
  let probeCompleted: boolean = false;
  try {
    const raw: VpeProbeState | undefined = vrRender.getVpeSdr2HdrProbeState(forceRefresh);
    if (raw !== undefined && raw !== null && typeof raw.tier === 'number') {
      state = {
        tier: raw.tier,
        envOk: raw.envOk === true,
        exactSdr2Hdr: raw.exactSdr2Hdr === true,
        baseCsc: raw.baseCsc === true,
        cscCreate: raw.cscCreate === true
      };
      probeCompleted = true;
    } else {
      const legacyOk: boolean = vrRender.isVpeSdr2HdrSupported(forceRefresh) === true;
      state.tier = legacyOk ? VPE_PROBE_TIER_EXACT : VPE_PROBE_TIER_UNSUPPORTED;
      state.exactSdr2Hdr = legacyOk;
      probeCompleted = true;
    }
  } catch (err) {
    DiagLog.record('COLOR', 'probe VPE state err=' + String(err));
    try {
      const legacyOk: boolean = vrRender.isVpeSdr2HdrSupported(forceRefresh) === true;
      state.tier = legacyOk ? VPE_PROBE_TIER_EXACT : VPE_PROBE_TIER_UNSUPPORTED;
      state.exactSdr2Hdr = legacyOk;
      probeCompleted = true;
    } catch (legacyErr) {
      DiagLog.record('COLOR', 'probe VPE support err=' + String(legacyErr));
    }
  }
  if (probeCompleted) {
    cachedVpeProbeChecked = true;
    cachedVpeProbeState = state;
  }
  const dispHdr: boolean = SafeArea.isDisplayHdrSupported();
  const dispBt2020: boolean = SafeArea.isDisplayBt2020Supported();
  const resolved: boolean = resolveVpeHardwareSupport(state.tier, dispHdr, dispBt2020);
  DiagLog.record(
    'COLOR',
    'probe VPE SDR2HDR tier=' + String(state.tier) +
      ' env=' + (state.envOk ? '1' : '0') +
      ' exact=' + (state.exactSdr2Hdr ? '1' : '0') +
      ' baseCsc=' + (state.baseCsc ? '1' : '0') +
      ' create=' + (state.cscCreate ? '1' : '0') +
      ' dispHdr=' + (dispHdr ? '1' : '0') +
      ' dispBt2020=' + (dispBt2020 ? '1' : '0') +
      ' supported=' + (resolved ? '1' : '0') +
      (forceRefresh ? ' refresh=1' : '')
  );
  return state;
}

let cachedSysAiHdrEnabled: boolean | null = null;
let sysAiHdrProbeStarted: boolean = false;
let sysAiHdrProbeDone: boolean = false;
let sysAiHdrProbeInFlight: Promise<boolean | null> | null = null;
let sysAiHdrRevision: number = 0;
let sysAiHdrProbeFalseCount: number = 0;
let sysAiHdrRecheckTimer: number = -1;
const colorCapabilityListeners: Set<() => void> = new Set<() => void>();
let globalSysAiHdrUnsub: (() => void) | null = null;
let lastForegroundAiHdrRefreshTs: number = 0;

// 兼容机型启动时的冷读或与开启通知冲突的查询仅延时复核一次。
// 等待首次确认时保留直连 Surface，收到开启结果再提交 AIHDR 亮度。
const SYS_AI_HDR_FALSE_RECHECK_MS: number = 4000;

function isCompatAiHdrProfile(dispAiHdr: boolean, dispHdr: boolean, dispBt2020: boolean, vpeTier: number): boolean {
  return !dispAiHdr && shouldProbeSystemAiHdr(dispAiHdr, dispHdr, dispBt2020, vpeTier);
}

function notifyColorCapabilityListeners(): void {
  colorCapabilityListeners.forEach((cb: () => void) => {
    try {
      cb();
    } catch (_e) {
    }
  });
}

/**
 * 应用一次系统 AI-HDR 状态推送（onStatusChange）：
 * - `isInitialSnapshot=true` 表示订阅瞬间平台同步回推的当前值，冷启兼容档不可信，由纯规则保持待定；
 * - 后续推送代表系统侧真实状态变化（含用户关闭开关），即时落盘并通知所有色彩舞台。
 */
export function applySystemAiHdrStatusPush(enabled: boolean, isInitialSnapshot: boolean = false): boolean {
  const dispAiHdr: boolean = SafeArea.isDisplayAiHdrSupported();
  const upd: SystemAiHdrStatusUpdate = resolveSystemAiHdrPushUpdate(
    enabled, cachedSysAiHdrEnabled, sysAiHdrProbeDone, dispAiHdr, isInitialSnapshot);
  if (!isInitialSnapshot || enabled || dispAiHdr) {
    // 即使开关值未变化，权威通知也会终止前一次冲突确认。
    sysAiHdrProbeFalseCount = upd.falseCount;
    sysAiHdrRevision += 1;
    if (sysAiHdrRecheckTimer >= 0) {
      clearTimeout(sysAiHdrRecheckTimer);
      sysAiHdrRecheckTimer = -1;
    }
  }
  if (!upd.changed) {
    DiagLog.record('COLOR', 'sysAiHdr status pushed enabled=' + (enabled ? '1' : '0') +
      (upd.pending ? ' keptPending=1' : ' ignored=unchanged') +
      (isInitialSnapshot ? ' initial=1' : ''));
    return false;
  }
  cachedSysAiHdrEnabled = upd.enabled;
  sysAiHdrProbeDone = upd.done;
  sysAiHdrProbeFalseCount = upd.falseCount;
  DiagLog.record('COLOR', 'sysAiHdr status pushed enabled=' + (enabled ? '1' : '0') +
    (upd.pending ? ' keptPending=1' : '') +
    (isInitialSnapshot ? ' initial=1' : ''));
  notifyColorCapabilityListeners();
  return true;
}

function ensureGlobalSysAiHdrSubscription(): void {
  if (globalSysAiHdrUnsub !== null) {
    return;
  }
  const dispAiHdr: boolean = SafeArea.isDisplayAiHdrSupported();
  const dispHdr: boolean = SafeArea.isDisplayHdrSupported();
  const dispBt2020: boolean = SafeArea.isDisplayBt2020Supported();
  const vpeTier: number = getVpeSdr2HdrProbeTier(false);
  if (!shouldProbeSystemAiHdr(dispAiHdr, dispHdr, dispBt2020, vpeTier)) {
    return;
  }
  // 部分设备订阅后不主动回推，窗口结束后的首个事件也须作为真实切换处理。
  const snapshotDeadline: number = Date.now() + SYS_AI_HDR_FALSE_RECHECK_MS;
  let initialPush: boolean = true;
  globalSysAiHdrUnsub = SafeArea.subscribeSystemAiHdrStatus((enabled: boolean) => {
    const isInitial: boolean = initialPush && Date.now() < snapshotDeadline;
    initialPush = false;
    applySystemAiHdrStatusPush(enabled, isInitial);
  }, true);
}

function releaseGlobalSysAiHdrSubscriptionIfIdle(): void {
  if (colorCapabilityListeners.size > 0 || globalSysAiHdrUnsub === null) {
    return;
  }
  if (sysAiHdrRecheckTimer >= 0) {
    clearTimeout(sysAiHdrRecheckTimer);
    sysAiHdrRecheckTimer = -1;
  }
  sysAiHdrRevision += 1;
  sysAiHdrProbeInFlight = null;
  sysAiHdrProbeFalseCount = 0;
  // 退订期间系统设置可能变化，下一次播放不能复用这次的开关结论。
  cachedSysAiHdrEnabled = null;
  sysAiHdrProbeDone = false;
  const unsub: () => void = globalSysAiHdrUnsub;
  globalSysAiHdrUnsub = null;
  try {
    unsub();
  } catch (_e) {
  }
}

/**
 * 订阅色彩/系统 AI-HDR 能力状态变化（异步 MediaKit 探测完成或用户切换系统画质增强开关时即时通知活跃播放舞台重算）；
 * - 采用按需懒启动 + 引用计数自动释放机制：全彩模式关闭时不触发任何底层 VPE/MediaKit 初始化，
 *   所有宿主卸载后自动注销 `videoProcessing.offStatusChange`。
 */
export function subscribeColorCapabilityChange(cb: () => void): () => void {
  const firstListener: boolean = colorCapabilityListeners.size === 0;
  colorCapabilityListeners.add(cb);
  if (sysAiHdrProbeStarted) {
    ensureGlobalSysAiHdrSubscription();
    if ((firstListener || !sysAiHdrProbeDone) && sysAiHdrRecheckTimer < 0 && sysAiHdrProbeInFlight === null) {
      sysAiHdrProbeFalseCount = 0;
      void probeSystemAiHdrEnabled(false);
    }
  }
  let active: boolean = true;
  return () => {
    if (!active) {
      return;
    }
    active = false;
    colorCapabilityListeners.delete(cb);
    releaseGlobalSysAiHdrSubscriptionIfIdle();
  };
}

/** 切回前台或从系统设置返回时轻量复核系统级 AI-HDR 开关，确保开关变更即时生效 */
export function refreshSystemAiHdrOnForeground(rawMode: string): void {
  const norm: string = normalizeSdrFullColorMode(rawMode);
  if (norm === SDR_FULL_COLOR_OFF) {
    return;
  }
  refreshSystemAiHdrIfStale();
}

// VPE 拒绝首帧时也复核一次，避免系统服务延迟就绪后一直停在 SDR。
// 与前台刷新共用节流，避免竖屏连刷时反复查询。
export function refreshSystemAiHdrIfStale(): void {
  const now: number = Date.now();
  if (now - lastForegroundAiHdrRefreshTs < 1200) {
    return;
  }
  lastForegroundAiHdrRefreshTs = now;
  void probeSystemAiHdrEnabled(true);
}

export function getCachedSystemAiHdrEnabled(): boolean | null {
  return cachedSysAiHdrEnabled;
}

export function isSystemAiHdrProbeDone(): boolean {
  return sysAiHdrProbeDone;
}

export async function probeSystemAiHdrEnabled(forceRefresh: boolean = false): Promise<boolean | null> {
  const dispAiHdr: boolean = SafeArea.isDisplayAiHdrSupported();
  const dispHdr: boolean = SafeArea.isDisplayHdrSupported();
  const dispBt2020: boolean = SafeArea.isDisplayBt2020Supported();
  const vpeTier: number = getVpeSdr2HdrProbeTier(false);
  if (!shouldProbeSystemAiHdr(dispAiHdr, dispHdr, dispBt2020, vpeTier)) {
    const changed: boolean = cachedSysAiHdrEnabled !== null || !sysAiHdrProbeDone;
    cachedSysAiHdrEnabled = null;
    sysAiHdrProbeDone = true;
    sysAiHdrProbeFalseCount = 0;
    sysAiHdrRevision += 1;
    if (changed) {
      notifyColorCapabilityListeners();
    }
    return null;
  }
  if (sysAiHdrProbeInFlight !== null) {
    return await sysAiHdrProbeInFlight;
  }
  sysAiHdrProbeStarted = true;
  if (colorCapabilityListeners.size > 0) {
    ensureGlobalSysAiHdrSubscription();
  }
  const compatProfile: boolean = isCompatAiHdrProfile(dispAiHdr, dispHdr, dispBt2020, vpeTier);
  const revision: number = sysAiHdrRevision;
  let deferredRecheck: boolean = false;
  const task: Promise<boolean | null> = (async (): Promise<boolean | null> => {
    let rawEnabled: boolean | null = null;
    let timeoutId: number = -1;
    try {
      const timeout: Promise<boolean | null> = new Promise<boolean | null>((resolve) => {
        timeoutId = setTimeout(() => resolve(null), 2000);
      });
      rawEnabled = await Promise.race([SafeArea.querySystemAiHdrEnabled(true), timeout]);
    } catch (_e) {
      rawEnabled = null;
    } finally {
      if (timeoutId >= 0) {
        clearTimeout(timeoutId);
      }
    }
    if (revision !== sysAiHdrRevision) {
      return cachedSysAiHdrEnabled;
    }
    // 设置页、多个舞台和前台刷新可能在同一复核窗口内重复查询。
    if (shouldDeferAiHdrProbe(rawEnabled, dispAiHdr, sysAiHdrRecheckTimer >= 0)) {
      return cachedSysAiHdrEnabled;
    }
    const prevEnabled: boolean | null = cachedSysAiHdrEnabled;
    const prevDone: boolean = sysAiHdrProbeDone;
    const upd: SystemAiHdrStatusUpdate = resolveSystemAiHdrProbeUpdate(
      rawEnabled, prevEnabled, prevDone, dispAiHdr, sysAiHdrProbeFalseCount);
    cachedSysAiHdrEnabled = upd.enabled;
    sysAiHdrProbeDone = upd.done;
    sysAiHdrProbeFalseCount = upd.falseCount;

    if (!upd.pending && sysAiHdrRecheckTimer >= 0) {
      clearTimeout(sysAiHdrRecheckTimer);
      sysAiHdrRecheckTimer = -1;
    }
    if (upd.scheduleRecheck && compatProfile) {
      deferredRecheck = true;
    }
    const rawFmts: number[] = SafeArea.getRawHdrFormatCodes();
    const resolvedTier: number = resolveAiHdrProbeTier(dispAiHdr, cachedSysAiHdrEnabled, vpeTier, dispHdr, dispBt2020);
    DiagLog.record(
      'COLOR',
      'probe AIHDR tier=' + String(resolvedTier) +
        ' dispAiHdr=' + (dispAiHdr ? '1' : '0') +
        ' sysAiHdr=' + (cachedSysAiHdrEnabled === null ? 'null' : (cachedSysAiHdrEnabled ? '1' : '0')) +
        ' vpeTier=' + String(vpeTier) +
        ' dispHdr=' + (dispHdr ? '1' : '0') +
        ' dispBt2020=' + (dispBt2020 ? '1' : '0') +
        ' rawHdr=' + rawFmts.join(',') +
        (upd.pending ? ' pendingRecheck=1' : '') +
        (forceRefresh ? ' refresh=1' : '')
    );
    if (upd.changed) {
      notifyColorCapabilityListeners();
    }
    return cachedSysAiHdrEnabled;
  })();
  sysAiHdrProbeInFlight = task;
  try {
    return await task;
  } finally {
    if (sysAiHdrProbeInFlight === task) {
      sysAiHdrProbeInFlight = null;
    }
    if (deferredRecheck && revision === sysAiHdrRevision && colorCapabilityListeners.size > 0) {
      if (sysAiHdrRecheckTimer >= 0) {
        clearTimeout(sysAiHdrRecheckTimer);
      }
      sysAiHdrRecheckTimer = setTimeout(() => {
        sysAiHdrRecheckTimer = -1;
        if (colorCapabilityListeners.size > 0) {
          void probeSystemAiHdrEnabled(true);
        }
      }, SYS_AI_HDR_FALSE_RECHECK_MS);
    }
  }
}

export function getVpeSdr2HdrProbeTier(forceRefresh: boolean = false): number {
  return readNativeVpeProbeState(forceRefresh).tier;
}

export function isVpeSdr2HdrHardwareSupported(forceRefresh: boolean = false): boolean {
  const probe: VpeProbeState = readNativeVpeProbeState(forceRefresh);
  return resolveVpeHardwareSupport(
    probe.tier,
    SafeArea.isDisplayHdrSupported(),
    SafeArea.isDisplayBt2020Supported()
  );
}

export function getAiHdrProbeTier(forceRefreshVpe: boolean = false): number {
  const dispAiHdr: boolean = SafeArea.isDisplayAiHdrSupported();
  const dispHdr: boolean = SafeArea.isDisplayHdrSupported();
  const dispBt2020: boolean = SafeArea.isDisplayBt2020Supported();
  const vpeTier: number = getVpeSdr2HdrProbeTier(forceRefreshVpe);
  if (!sysAiHdrProbeStarted && shouldProbeSystemAiHdr(dispAiHdr, dispHdr, dispBt2020, vpeTier)) {
    void probeSystemAiHdrEnabled(false);
  }
  return resolveAiHdrProbeTier(dispAiHdr, cachedSysAiHdrEnabled, vpeTier, dispHdr, dispBt2020);
}

/**
 * 判断当前是否命中「系统侧已开启 AI-HDR（含 MediaKit 兼容放行档）、且原生 HdrType.AIHDR 已确认就绪」：
 * - 兼容档（屏幕未上报 VIDEO_AIHDR 但 MediaKit 返回 aiHdr.enabled === true，如 Mate 90 Pro Max）运行时
 *   优先保留系统 AI-HDR 通道，不再无条件强制桥接为硬件 VPE BT.2020；
 * - 仅当系统侧返回 false/未知 或屏幕上报 VIDEO_AIHDR 却返回 false 时，才判定 `aiHdrNativeReady=false`
 *   走既有 VPE 自动桥接与诚实提示。
 */
export function isSystemAiHdrCapabilityActive(
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean,
  sysAiHdrProbeDone: boolean = true
): boolean {
  return isNativeSystemAiHdrConfirmedReady(
    displayAiHdrReported,
    sysAiHdrEnabled,
    displayHdrSupported,
    displayBt2020Supported,
    sysAiHdrProbeDone
  );
}

export function isAiHdrHardwareSupported(forceRefreshVpe: boolean = false): boolean {
  return getAiHdrProbeTier(forceRefreshVpe) >= AI_HDR_PROBE_TIER_COMPAT_FALLBACK;
}

export function getSdrColorCapabilities(forceRefreshVpe: boolean = false): SdrColorCapabilities {
  const aiHdrOk: boolean = isAiHdrHardwareSupported(forceRefreshVpe);
  return {
    aiHdrSupported: aiHdrOk,
    vpeHardwareSupported: isVpeSdr2HdrHardwareSupported(false)
  };
}

export function resolveEffectiveColorPlan(
  rawMode: string,
  nativeHdrActive: boolean,
  vrActive: boolean,
  audioOnly: boolean,
  videoW: number,
  videoH: number,
  vpeRuntimeFailed: boolean
): EffectiveColorPlan {
  const normalized: string = normalizeSdrFullColorMode(rawMode);
  const needSdrProbe: boolean = !audioOnly && !vrActive && !nativeHdrActive &&
    (normalized === SDR_FULL_COLOR_AI_HDR || normalized === SDR_FULL_COLOR_VPE_BT2020);
  const aiHdrSupported: boolean = needSdrProbe ? isAiHdrHardwareSupported(false) : false;
  const vpeSupported: boolean = needSdrProbe ? isVpeSdr2HdrHardwareSupported(false) : false;
  const aiHdrNativeReady: boolean = needSdrProbe
    ? isNativeSystemAiHdrConfirmedReady(
        SafeArea.isDisplayAiHdrSupported(),
        cachedSysAiHdrEnabled,
        SafeArea.isDisplayHdrSupported(),
        SafeArea.isDisplayBt2020Supported(),
        sysAiHdrProbeDone
      )
    : true;
  const plan: PureColorPlan = resolvePureColorPlan({
    rawMode: normalized,
    nativeHdrActive: nativeHdrActive,
    vrActive: vrActive,
    audioOnly: audioOnly,
    videoW: videoW,
    videoH: videoH,
    aiHdrSupported: aiHdrSupported,
    vpeHardwareSupported: vpeSupported,
    vpeRuntimeFailed: vpeRuntimeFailed,
    aiHdrNativeReady: aiHdrNativeReady,
    aiHdrPending: needSdrProbe && !sysAiHdrProbeDone && cachedSysAiHdrEnabled === null &&
      !SafeArea.isDisplayAiHdrSupported()
  });
  return {
    surfaceKind: plan.surfaceKind,
    hdrBrightness: plan.hdrBrightness,
    hdrType: plan.hdrKind === 'aihdr' ? HdrType.AIHDR : HdrType.DEFAULT,
    wantWideGamut: plan.wantWideGamut,
    effectiveMode: plan.effectiveMode
  };
}

/**
 * SDR 全彩视频原生增强桥接控制器（硬件 VPE BT.2020 HLG）：
 * - 隔离独立 XComponent Display Surface，返回供 AVPlayer 渲染的中间 videoSurfaceId；
 * - VPE 运行期间自动监听错误标志，触发运行时异常时立即回调上层无缝回退直连 Surface，杜绝黑屏。
 */
export class VideoColorController {
  private sessionId: number = 0;
  private activeKind: 'vpe' | '' = '';
  private displaySurfaceId: string = '';
  private videoSurfaceId: string = '';
  private paused: boolean = false;
  private errPollTimer: number = -1;
  private errNotified: boolean = false;
  private onRuntimeErrorCb: ((kind: 'vpe') => void) | null = null;

  setOnRuntimeError(cb: ((kind: 'vpe') => void) | null): void {
    this.onRuntimeErrorCb = cb;
  }

  isAttached(): boolean {
    return this.sessionId > 0 && this.videoSurfaceId !== '';
  }

  getActiveKind(): 'vpe' | '' {
    return this.activeKind;
  }

  getVideoSurfaceId(): string {
    return this.videoSurfaceId;
  }

  getDisplaySurfaceId(): string {
    return this.displaySurfaceId;
  }

  attachDisplaySurface(
    displaySurfaceId: string,
    widthPx: number,
    heightPx: number,
    kind: 'vpe'
  ): string {
    if (displaySurfaceId === '') {
      return '';
    }
    if (this.sessionId > 0 && this.displaySurfaceId === displaySurfaceId &&
      this.activeKind === kind && this.videoSurfaceId !== '') {
      this.resize(widthPx, heightPx);
      return this.videoSurfaceId;
    }
    this.detach();
    const safeW: number = Math.max(64, Math.round(Number.isFinite(widthPx) ? widthPx : 1080));
    const safeH: number = Math.max(64, Math.round(Number.isFinite(heightPx) ? heightPx : 608));
    const nativeMode: number = NATIVE_COLOR_MODE_VPE;
    try {
      const handle: VrSessionHandle = vrRender.createColorSession(displaySurfaceId, safeW, safeH, nativeMode);
      if (handle.sessionId > 0 && handle.videoSurfaceId !== '') {
        this.sessionId = handle.sessionId;
        this.activeKind = kind;
        this.displaySurfaceId = displaySurfaceId;
        this.videoSurfaceId = handle.videoSurfaceId;
        this.paused = false;
        this.errNotified = false;
        this.startErrorWatch();
        DiagLog.record('COLOR', 'attach ok kind=' + kind + ' sid=' + String(this.sessionId) +
          ' size=' + String(safeW) + 'x' + String(safeH));
        return this.videoSurfaceId;
      }
      DiagLog.record('COLOR', 'attach failed empty handle kind=' + kind);
    } catch (err) {
      DiagLog.record('COLOR', 'attach exception kind=' + kind + ' err=' + String(err));
    }
    return '';
  }

  resize(widthPx: number, heightPx: number): void {
    if (this.sessionId <= 0) {
      return;
    }
    const safeW: number = Math.max(64, Math.round(Number.isFinite(widthPx) ? widthPx : 0));
    const safeH: number = Math.max(64, Math.round(Number.isFinite(heightPx) ? heightPx : 0));
    if (safeW < 64 || safeH < 64) {
      return;
    }
    try {
      vrRender.resizeColorSession(this.sessionId, safeW, safeH);
    } catch (_e) {
    }
  }

  setPaused(paused: boolean): void {
    this.paused = paused;
    if (this.sessionId > 0) {
      try {
        vrRender.setColorPaused(this.sessionId, paused);
      } catch (_e) {
      }
    }
  }

  detach(): void {
    this.stopErrorWatch();
    const sid: number = this.sessionId;
    const oldKind: string = this.activeKind;
    this.sessionId = 0;
    this.activeKind = '';
    this.displaySurfaceId = '';
    this.videoSurfaceId = '';
    this.errNotified = false;
    if (sid > 0) {
      try {
        vrRender.destroyColorSession(sid);
        DiagLog.record('COLOR', 'detach ok kind=' + oldKind + ' sid=' + String(sid));
      } catch (err) {
        DiagLog.record('COLOR', 'detach err=' + String(err));
      }
    }
  }

  private startErrorWatch(): void {
    this.stopErrorWatch();
    const sid: number = this.sessionId;
    const kind: 'vpe' | '' = this.activeKind;
    if (sid <= 0 || kind === '') {
      return;
    }
    this.errPollTimer = setInterval(() => {
      if (this.sessionId !== sid || this.errNotified) {
        this.stopErrorWatch();
        return;
      }
      try {
        if (vrRender.hasColorSessionError(sid)) {
          this.errNotified = true;
          this.stopErrorWatch();
          let errCode: number = 0;
          try {
            if (typeof vrRender.getColorSessionErrorCode === 'function') {
              errCode = vrRender.getColorSessionErrorCode(sid);
            }
          } catch (_ce) {
          }
          DiagLog.record('COLOR', 'runtime error detected kind=' + kind + ' sid=' + String(sid) + ' code=' + String(errCode));
          if (this.onRuntimeErrorCb !== null) {
            this.onRuntimeErrorCb(kind);
          }
        }
      } catch (_e) {
      }
    }, 200);
  }

  private stopErrorWatch(): void {
    if (this.errPollTimer >= 0) {
      clearInterval(this.errPollTimer);
      this.errPollTimer = -1;
    }
  }
}

/**
 * 跨播放端统一全彩舞台宿主（点播 PlayerPage / 直播 LivePlayerPage / 悬浮小窗 InAppPip 共用）：
 * - 收口单舞台的全部非 UI 色彩管线状态（Surface ID、失败回退标志、上次偏好值、detach 与 PiP 解除）；
 * - 宿主仅需持有 1 个 @State EffectiveColorPlan + 1 个 VideoColorStageHost，杜绝多处复制样板与大文件膨胀。
 */
export class VideoColorStageHost {
  readonly ctrl: VideoColorController = new VideoColorController();
  private plan: EffectiveColorPlan = createDefaultColorPlan();
  private videoSurfaceId: string = '';
  private displaySurfaceId: string = '';
  private vpeFailed: boolean = false;
  private lastPrefMode: string = SDR_FULL_COLOR_OFF;

  constructor(initialPrefMode: string = SDR_FULL_COLOR_OFF) {
    this.lastPrefMode = normalizeSdrFullColorMode(initialPrefMode);
  }

  setOnRuntimeError(cb: ((kind: 'vpe') => void) | null): void {
    this.ctrl.setOnRuntimeError(cb);
  }

  getPlan(): EffectiveColorPlan {
    return this.plan;
  }

  isDirect(): boolean {
    return this.plan.surfaceKind === 'direct';
  }

  wantWideGamut(): boolean {
    return this.plan.wantWideGamut;
  }

  resetFailures(): void {
    this.vpeFailed = false;
  }

  resetVpeFailure(): void {
    this.vpeFailed = false;
  }

  resetFailuresIfPrefChanged(rawMode: string): void {
    const norm: string = normalizeSdrFullColorMode(rawMode);
    if (norm !== this.lastPrefMode) {
      this.vpeFailed = false;
    }
  }

  markFailed(kind: 'vpe'): void {
    if (kind === 'vpe' && !this.vpeFailed) {
      this.vpeFailed = true;
      refreshSystemAiHdrIfStale();
    }
  }

  syncPlan(input: ColorStageSyncInput): ColorStageSyncOutcome {
    const selMode: string = normalizeSdrFullColorMode(input.rawMode);
    this.lastPrefMode = selMode;
    const nextPlan: EffectiveColorPlan = resolveEffectiveColorPlan(
      selMode,
      input.nativeHdrActive,
      input.vrActive,
      input.audioOnly,
      input.videoW,
      input.videoH,
      this.vpeFailed
    );
    const prevPlan: EffectiveColorPlan = this.plan;
    const surfaceKindChanged: boolean = nextPlan.surfaceKind !== prevPlan.surfaceKind;
    if (surfaceKindChanged) {
      if (prevPlan.surfaceKind !== 'direct') {
        const oldSid: string = this.videoSurfaceId;
        this.ctrl.detach();
        this.videoSurfaceId = '';
        this.displaySurfaceId = '';
        if (oldSid !== '' && input.avCtrl !== null) {
          input.avCtrl.markSurfaceDetached(oldSid);
        }
      } else if (input.directSurfaceId !== '' && input.avCtrl !== null) {
        input.avCtrl.markSurfaceDetached(input.directSurfaceId);
      }
      if (nextPlan.surfaceKind !== 'direct' && input.teardownStandbyPipOnNonDirect === true && input.avCtrl !== null) {
        void input.avCtrl.teardownStandbyPiP();
      }
    }
    this.plan = nextPlan;
    if (nextPlan.effectiveMode !== prevPlan.effectiveMode || surfaceKindChanged) {
      DiagLog.record(
        'COLOR',
        'stage plan raw=' + selMode +
          ' eff=' + nextPlan.effectiveMode +
          ' surf=' + nextPlan.surfaceKind +
          ' hdrB=' + String(nextPlan.hdrBrightness) +
          ' hdrT=' + String(nextPlan.hdrType)
      );
    }
    return {
      plan: nextPlan,
      planChanged: !colorPlanEqual(prevPlan, nextPlan),
      surfaceKindChanged: surfaceKindChanged
    };
  }

  onVideoSurfaceReady(videoSid: string, displaySid: string = ''): void {
    this.videoSurfaceId = videoSid;
    this.displaySurfaceId = displaySid;
  }

  onVideoSurfaceDestroyed(videoSid: string, avCtrl: AvPlayerController | null): void {
    if (this.videoSurfaceId === videoSid) {
      this.videoSurfaceId = '';
      this.displaySurfaceId = '';
    }
    if (avCtrl !== null && videoSid !== '') {
      avCtrl.markSurfaceDetached(videoSid);
    }
  }

  effectiveSurfaceId(directSurfaceId: string): string {
    return this.plan.surfaceKind !== 'direct' ? this.videoSurfaceId : directSurfaceId;
  }

  snapDisplaySurfaceId(directSurfaceId: string): string {
    if (this.plan.surfaceKind !== 'direct' && this.displaySurfaceId !== '') {
      return this.displaySurfaceId;
    }
    return directSurfaceId;
  }

  setPausedIfActive(paused: boolean): void {
    if (this.plan.surfaceKind !== 'direct') {
      this.ctrl.setPaused(paused);
    }
  }

  detach(resetState: boolean = false): EffectiveColorPlan {
    this.ctrl.detach();
    this.videoSurfaceId = '';
    this.displaySurfaceId = '';
    if (resetState) {
      this.plan = createDefaultColorPlan();
      this.vpeFailed = false;
    }
    return this.plan;
  }

  /** 无缝移交活跃 AvPlayerController（如进出应用内小窗）前先释放本宿主色彩会话并解除旧输入 Surface 绑定 */
  detachForHandoff(ctrl: AvPlayerController | null): EffectiveColorPlan {
    const oldColorSid: string = this.plan.surfaceKind !== 'direct' ? this.videoSurfaceId : '';
    const nextPlan: EffectiveColorPlan = this.detach(true);
    if (ctrl !== null && oldColorSid !== '') {
      ctrl.markSurfaceDetached(oldColorSid);
    }
    return nextPlan;
  }

  dispose(): void {
    this.ctrl.setOnRuntimeError(null);
    this.detach(true);
  }
}
