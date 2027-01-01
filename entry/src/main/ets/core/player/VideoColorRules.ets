/**
 * SDR 全彩视频增强纯逻辑规则模块（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * - 统一管理 3 档增强模式（off / ai_hdr / vpe_bt2020）、VPE 分辨率边界（300..3000）
 *   与安全回退决策树（原生 HDR 优先、VR/纯音频隔离、VPE 超 4K/失败自动回退 AI-HDR 或原 SDR）；
 * - 历史已下线的 `gl_vivid` 配置在归一化时自动安全回退为 `off`。
 */

export const SDR_FULL_COLOR_OFF: string = 'off';
export const SDR_FULL_COLOR_AI_HDR: string = 'ai_hdr';
export const SDR_FULL_COLOR_VPE_BT2020: string = 'vpe_bt2020';
export const SDR_FULL_COLOR_AI_HDR_PENDING: string = 'ai_hdr_pending';
export const SDR_FULL_COLOR_AI_HDR_INACTIVE: string = 'ai_hdr_inactive';

export const SDR_FULL_COLOR_MODES: string[] = [
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_VPE_BT2020
];

export const VPE_SDR2HDR_MIN_EDGE: number = 300;
export const VPE_SDR2HDR_MAX_EDGE: number = 3000;

export const VPE_PROBE_TIER_UNSUPPORTED: number = 0;
export const VPE_PROBE_TIER_ENGINE_FALLBACK: number = 1;
export const VPE_PROBE_TIER_EXACT: number = 2;

export const AI_HDR_PROBE_TIER_UNSUPPORTED: number = 0;
export const AI_HDR_PROBE_TIER_COMPAT_FALLBACK: number = 1;
export const AI_HDR_PROBE_TIER_EXACT: number = 2;

export type ColorSurfaceKind = 'direct' | 'vpe';
export type ColorHdrKind = 'default' | 'aihdr';
export type SdrColorStatusTone = 'active' | 'warn' | 'muted';

/**
 * 将鸿蒙 `display.colorSpaces` (`colorSpaceManager.ColorSpace`) 数值集合归并为易读广色域标签（按 BT.2020 / Display P3 / sRGB 排序去重）：
 * - BT.2020：BT2020_HLG(9) / BT2020_PQ(10) / BT2020_HLG_LIMIT(19) / BT2020_PQ_LIMIT(20) / LINEAR_BT2020(25) / H_LOG(26) / DISPLAY_BT2020_SRGB(27)；
 * - Display P3：DCI_P3(2) / DISPLAY_P3(3) / P3_HLG(11) / P3_PQ(12) / DISPLAY_P3_LIMIT(14) / P3_HLG_LIMIT(21) / P3_PQ_LIMIT(22) / LINEAR_P3(23)；
 * - sRGB：SRGB(4) / SRGB_LIMIT(15) / LINEAR_SRGB(24)。
 */
export function extractDisplayColorSpaceLabels(codes: number[]): string[] {
  let hasBt2020: boolean = false;
  let hasP3: boolean = false;
  let hasSrgb: boolean = false;
  if (Array.isArray(codes)) {
    for (let i = 0; i < codes.length; i++) {
      const c: number = Number(codes[i]);
      if (c === 9 || c === 10 || c === 19 || c === 20 || c === 25 || c === 26 || c === 27) {
        hasBt2020 = true;
      } else if (c === 2 || c === 3 || c === 11 || c === 12 || c === 14 || c === 21 || c === 22 || c === 23) {
        hasP3 = true;
      } else if (c === 4 || c === 15 || c === 24) {
        hasSrgb = true;
      }
    }
  }
  const labels: string[] = [];
  if (hasBt2020) {
    labels.push('BT.2020');
  }
  if (hasP3) {
    labels.push('Display P3');
  }
  if (hasSrgb) {
    labels.push('sRGB');
  }
  return labels;
}

export function hasDisplayBt2020ColorSpace(codes: number[]): boolean {
  return extractDisplayColorSpaceLabels(codes).indexOf('BT.2020') >= 0;
}

/**
 * 综合两级原生 VPE 探测等级与当前屏幕 HDR / BT.2020 硬件能力判定是否开放 VPE BT.2020 硬件升转：
 * - Tier 2（`VPE_PROBE_TIER_EXACT`）：CAPI 静态能力表直接命中 SDR2HDR 组合，直接放行；
 * - Tier 1（`VPE_PROBE_TIER_ENGINE_FALLBACK`）：系统存在厂商 VPE CSC 扩展库且实测可创建 CSC 处理器，
 *   但 CAPI 静态能力表未收录 API 22+ SDR2HDR 映射项（Mate 90 Pro Max 等鸿蒙机型典型表现）；
 *   仅当屏幕同时具备硬件 HDR 或 BT.2020 广色域能力时放行，避免纯 SDR 虚拟屏误开启；
 * - Tier 0（`VPE_PROBE_TIER_UNSUPPORTED`）：无厂商 VPE CSC 插件或无法创建实例，直接判定不支持。
 */
export function resolveVpeHardwareSupport(
  probeTier: number,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean
): boolean {
  if (probeTier >= VPE_PROBE_TIER_EXACT) {
    return true;
  }
  if (probeTier >= VPE_PROBE_TIER_ENGINE_FALLBACK) {
    return displayHdrSupported || displayBt2020Supported;
  }
  return false;
}

export function sdrColorVpeProbeStatusText(vpeSupported: boolean, probeTier: number): string {
  if (!vpeSupported) {
    return '当前设备系统未开放 VPE SDR2HDR 管线';
  }
  if (probeTier >= VPE_PROBE_TIER_EXACT) {
    return '支持（系统已声明 SDR2HDR，\u22643000\u00D73000 生效，超 3000px 自动回退）';
  }
  return '兼容尝试（已就绪 VPE 硬件转换引擎，未声明 SDR2HDR，异常自动回退）';
}

/**
 * 判断是否应当调用 MediaKit `videoProcessing.createVideoProcessor().getStatus()` 探测系统级 AI-HDR 状态：
 * - 屏幕显式上报 `VIDEO_AIHDR` 时必须探测；
 * - 屏幕具备硬件 HDR 或 BT.2020 广色域、或系统具备厂商 VPE 引擎（Tier >= 1）时允许兼容探测，
 *   避免 Mate 90 Pro Max（HarmonyOS 7.0）等机型因 `display.hdrFormats` 未上报 `VIDEO_AIHDR(8)` 被误拦；
 * - 纯 SDR 且无 VPE 引擎的虚拟屏 / 模拟器返回 false，杜绝底层返回 `aiHdrEnabled=0` 引发误报与无效 VPE 错误日志。
 */
export function shouldProbeSystemAiHdr(
  displayAiHdrReported: boolean,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean,
  vpeProbeTier: number
): boolean {
  return displayAiHdrReported ||
    displayHdrSupported ||
    displayBt2020Supported ||
    vpeProbeTier >= VPE_PROBE_TIER_ENGINE_FALLBACK;
}

/**
 * 两级系统 AI-HDR（`XComponent.hdrBrightness(1.0, HdrType.AIHDR)`）能力探测决策：
 * - Tier 2（`AI_HDR_PROBE_TIER_EXACT`）：屏幕 `display.hdrFormats` 上报 `VIDEO_AIHDR(8)`，
 *   或 MediaKit `videoProcessing.getStatus().aiHdr.enabled === true`（底层 `VpeVideo::IsSupported(VIDEO_TYPE_AIHDR_ENHANCER)` 直接确认）；
 * - Tier 1（`AI_HDR_PROBE_TIER_COMPAT_FALLBACK`）：屏幕未上报 `VIDEO_AIHDR(8)`，但同时满足
 *   厂商 VPE 硬件引擎就绪（`vpeProbeTier >= 1`）+ 硬件 HDR 屏幕 + BT.2020 广色域（Mate 90 Pro Max 7.0 ROM 实测画像）；
 *   放行 `HdrType.AIHDR` 调用（底层 `RSVpeManager::EnableVpeVideo` 与 RenderService 在无插件时自动安全回退 `HdrType.DEFAULT`，零崩溃零额外开销）；
 * - Tier 0（`AI_HDR_PROBE_TIER_UNSUPPORTED`）：无上述条件（模拟器 / 纯 SDR / 缺 BT.2020 或缺 VPE），判定不支持。
 */
export function resolveAiHdrProbeTier(
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  vpeProbeTier: number,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean
): number {
  if (displayAiHdrReported) {
    return AI_HDR_PROBE_TIER_EXACT;
  }
  if (sysAiHdrEnabled === true && (displayHdrSupported || displayBt2020Supported)) {
    return AI_HDR_PROBE_TIER_EXACT;
  }
  if (vpeProbeTier >= VPE_PROBE_TIER_ENGINE_FALLBACK && displayHdrSupported && displayBt2020Supported) {
    return AI_HDR_PROBE_TIER_COMPAT_FALLBACK;
  }
  return AI_HDR_PROBE_TIER_UNSUPPORTED;
}

export function resolveAiHdrHardwareSupport(
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  vpeProbeTier: number,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean
): boolean {
  return resolveAiHdrProbeTier(
    displayAiHdrReported,
    sysAiHdrEnabled,
    vpeProbeTier,
    displayHdrSupported,
    displayBt2020Supported
  ) >= AI_HDR_PROBE_TIER_COMPAT_FALLBACK;
}

/**
 * 判断当前设备与系统是否「确认原生系统 AI-HDR（XComponent HdrType.AIHDR）可直接生效」：
 * - 官方规范（XComponent hdrBrightness API 24+）约定 `HdrType.AIHDR` 需屏幕 `display.hdrFormats` 包含
 *   `HDRFormat.VIDEO_AIHDR(8)` 才保证生效；但 Mate 90 Pro Max 等新机 HarmonyOS 7.0 ROM 存在
 *   「`display.hdrFormats` 未上报 VIDEO_AIHDR(8)（rawHdr=1..7），系统 MediaKit 却返回
 *   `aiHdr.enabled === true`」的兼容画像，且实际 `HdrType.AIHDR` 调用可触发系统 AI-HDR 增强；
 * - 因此判定顺序为：
 *   1. 系统侧明确返回关闭（`sysAiHdrEnabled === false`）→ 不确认生效；
 *   2. 屏幕上报 VIDEO_AIHDR(8) → 确认生效；
 *   3. `sysAiHdrEnabled === true` 且屏幕具备硬件 HDR 或 BT.2020 广色域 → 确认生效（兼容档放行，
 *      对应 #869「Mate90 Pro Max 系统 ai-hdr 仍然无效」：此前将兼容档在探测完成后判为未就绪，
 *      直接锁回 `HdrType.DEFAULT` 并强制桥接 VPE，导致系统 AI-HDR 永远无法下发）；
 *   4. 异步探测尚未完成（`sysAiHdrProbeDone === false` 且 `sysAiHdrEnabled === null`）→ 暂按待定返回 `true`，
 *      避免冷启首帧误切换 Surface；探测完成后由能力变更订阅即时重算。
 */
export function isNativeSystemAiHdrConfirmedReady(
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  displayHdrSupported: boolean,
  displayBt2020Supported: boolean,
  sysAiHdrProbeDone: boolean = true
): boolean {
  if (sysAiHdrEnabled === false) {
    return false;
  }
  if (displayAiHdrReported) {
    return true;
  }
  if (sysAiHdrEnabled === true && (displayHdrSupported || displayBt2020Supported)) {
    return true;
  }
  return !sysAiHdrProbeDone;
}

export function shouldDeferAiHdrProbe(raw: boolean | null, reported: boolean, awaitingRecheck: boolean): boolean {
  return awaitingRecheck && !reported && raw !== true;
}

export interface SystemAiHdrStatusUpdate {
  enabled: boolean | null;
  done: boolean;
  falseCount: number;
  changed: boolean;
  pending: boolean;
  scheduleRecheck: boolean;
}

function buildSystemAiHdrStatusUpdate(
  enabled: boolean | null,
  done: boolean,
  falseCount: number,
  pending: boolean,
  scheduleRecheck: boolean,
  prevEnabled: boolean | null,
  prevDone: boolean
): SystemAiHdrStatusUpdate {
  return {
    enabled: enabled,
    done: done,
    falseCount: falseCount,
    changed: prevEnabled !== enabled || prevDone !== done,
    pending: pending,
    scheduleRecheck: scheduleRecheck
  };
}

/**
 * 归并一次系统 AI-HDR 状态探测结果（MediaKit `videoProcessing.getStatus()`）：
 * - `true`：立即确认系统侧已开启；
 * - 兼容设备上，首次关闭读数可能来自尚未就绪的服务。保留当前状态，延时复核一次。
 *   开启通知之后的首次冲突读数同样复核。已确认关闭或屏幕明确声明支持时不延迟关闭。
 * - 查询失败不覆盖已确认的开关。连续无法读取时结束等待，由播放策略选择 VPE 或 SDR。
 */
export function resolveSystemAiHdrProbeUpdate(
  rawEnabled: boolean | null,
  prevEnabled: boolean | null,
  prevDone: boolean,
  displayAiHdrReported: boolean,
  prevFalseCount: number
): SystemAiHdrStatusUpdate {
  if (rawEnabled === true) {
    return buildSystemAiHdrStatusUpdate(true, true, 0, false, false, prevEnabled, prevDone);
  }
  if (rawEnabled === false) {
    if (!displayAiHdrReported && prevEnabled !== false && prevFalseCount === 0) {
      return buildSystemAiHdrStatusUpdate(prevEnabled, prevDone, 1, true, true, prevEnabled, prevDone);
    }
    return buildSystemAiHdrStatusUpdate(
      false, true, prevFalseCount + 1, false, false, prevEnabled, prevDone);
  }
  if (prevEnabled !== null) {
    return buildSystemAiHdrStatusUpdate(
      prevEnabled, prevDone, 0, false, false, prevEnabled, prevDone);
  }
  if (!displayAiHdrReported && !prevDone && prevFalseCount === 0) {
    return buildSystemAiHdrStatusUpdate(null, false, 1, true, true, prevEnabled, prevDone);
  }
  return buildSystemAiHdrStatusUpdate(null, true, prevFalseCount, false, false, prevEnabled, prevDone);
}

/**
 * 归并系统推送（`onStatusChange`，订阅瞬间会立即回推一次当前值）：
 * - `true`：确认开启；
 * - `false` 且屏幕已上报 `VIDEO_AIHDR`：权威关闭；
 * - `false` 且屏幕未上报 `VIDEO_AIHDR`：
 *   - 订阅瞬间的首次快照（`isInitialSnapshot === true`）可能只是冷启/服务未就绪瞬时值：
 *     此前待定时继续保持待定（不抢跑覆盖原生 `HdrType.AIHDR`），此前已确认开启/关闭/不可读时保持原状态；
 *   - 非首次快照（`onStatusChange` 仅在状态变化时回调）→ 视为用户真实切换关闭，确认落盘 `false`。
 */
export function resolveSystemAiHdrPushUpdate(
  enabled: boolean,
  prevEnabled: boolean | null,
  prevDone: boolean,
  displayAiHdrReported: boolean,
  isInitialSnapshot: boolean = false
): SystemAiHdrStatusUpdate {
  if (enabled) {
    return buildSystemAiHdrStatusUpdate(true, true, 0, false, false, prevEnabled, prevDone);
  }
  if (!displayAiHdrReported && isInitialSnapshot) {
    if (prevEnabled === true) {
      return buildSystemAiHdrStatusUpdate(true, true, 0, false, false, prevEnabled, prevDone);
    }
    if (prevEnabled === false && prevDone) {
      return buildSystemAiHdrStatusUpdate(false, true, 1, false, false, prevEnabled, prevDone);
    }
    if (prevEnabled === null && prevDone) {
      return buildSystemAiHdrStatusUpdate(null, true, 0, false, false, prevEnabled, prevDone);
    }
    return buildSystemAiHdrStatusUpdate(null, false, 0, true, false, prevEnabled, prevDone);
  }
  return buildSystemAiHdrStatusUpdate(false, true, 1, false, false, prevEnabled, prevDone);
}

export function sdrColorAiHdrProbeStatusText(
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  aiHdrProbeTier: number
): string {
  if (displayAiHdrReported) {
    return '支持（屏幕已上报 VIDEO_AIHDR，可触发原生 HdrType.AIHDR 提亮）';
  }
  if (aiHdrProbeTier >= AI_HDR_PROBE_TIER_EXACT && sysAiHdrEnabled === true) {
    return '系统 MediaKit 已确认开关开启，播放时将请求 AI-HDR 提亮';
  }
  if (aiHdrProbeTier >= AI_HDR_PROBE_TIER_EXACT) {
    return '兼容放行（屏幕未上报 VIDEO_AIHDR）';
  }
  if (aiHdrProbeTier >= AI_HDR_PROBE_TIER_COMPAT_FALLBACK) {
    return '兼容放行（屏幕未上报 VIDEO_AIHDR，系统 HdrType.AIHDR 未激活时会尝试 VPE 增强）';
  }
  return '当前屏幕不支持（需硬件支持 VIDEO_AIHDR）';
}

export function sdrColorSysAiHdrStatusText(
  aiHdrSupported: boolean,
  displayAiHdrReported: boolean,
  sysAiHdrEnabled: boolean | null,
  aiHdrProbeTier: number = AI_HDR_PROBE_TIER_UNSUPPORTED,
  sysAiHdrProbeDone: boolean = true
): string {
  if (!aiHdrSupported) {
    return '当前设备不支持 AI-HDR 硬件管线';
  }
  if (sysAiHdrEnabled === true) {
    return '系统侧已开启';
  }
  if (sysAiHdrEnabled === false) {
    return displayAiHdrReported
      ? '系统侧未开启（可在系统显示设置中检查画质增强）'
      : '系统侧返回未开启（请检查系统「显示和亮度」中的画质增强开关）';
  }
  if (!sysAiHdrProbeDone) {
    return '系统状态待确认（将优先尝试系统 AI-HDR 通道）';
  }
  return '当前系统未开放该只读状态';
}

// MediaKit 返回数字枚举，部分固件返回名称。负值和未知占位符不能触发 HDR 提亮。
export function isHdrTrackMetadata(raw: Object | undefined | null): boolean {
  if (raw === undefined || raw === null) {
    return false;
  }
  const tag: string = String(raw).trim().toLowerCase();
  if (/^[0-9]+$/.test(tag)) {
    return Number(tag) > 0;
  }
  return /^(av_hdr_type_)?(hdr|hdr10\+?|hdr10_plus|vivid|hdr_vivid|hlg|pq|dolby[ _-]?vision)$/.test(tag);
}

export interface PureColorPlanInput {
  rawMode: string;
  nativeHdrActive: boolean;
  vrActive: boolean;
  audioOnly: boolean;
  videoW: number;
  videoH: number;
  aiHdrSupported: boolean;
  vpeHardwareSupported: boolean;
  vpeRuntimeFailed: boolean;
  aiHdrNativeReady?: boolean;
  aiHdrPending?: boolean;
}

export interface PureColorPlan {
  surfaceKind: ColorSurfaceKind;
  hdrBrightness: number;
  hdrKind: ColorHdrKind;
  wantWideGamut: boolean;
  effectiveMode: string; // 'native_hdr' | 'ai_hdr' | 'ai_hdr_inactive' | 'vpe_bt2020' | 'off'
}

export interface NativeHdrBoostDecisionInput {
  controllerHdrActive: boolean;
  activeQualityId: number;
  requestedQualityId: number;
  bundleCanPlayDolbyVision: boolean;
  hdrPlayEnabled: boolean;
}

/**
 * 统一判定当前播放舞台是否应开启原生 HDR 峰值亮度提亮（`hdrBrightness(1.0, HdrType.DEFAULT)`）：
 * - 优先以控制器已落定的真实在播轨清晰度 `activeQualityId` 作为权威依据，避免首播/切集/降级期间
 *   宿主 UI 尚停留在预请求的 `126`（杜比视界）而误将已落点至 `125`（HDR 真彩）的 HDR10/HLG 片源
 *   判定为「不支持的杜比视界」，导致 `AVPlayer` 已以 BT.2020 色域解码送显但 `XComponent.hdrBrightness`
 *   被锁死在 `0.0`（表现为仅色域匹配、亮度停留在 SDR 参考白，须手动重切 HDR 才恢复提亮）；
 * - 仅当真实在播轨本身确为 `126`（杜比视界）且当前片源/策略不可直出时抑制提亮；
 * - 用户在全局关闭 `hdrPlayEnabled` 时，若真实在播轨本身为显式 HDR 档位（`125` / 可播 `126`），仍保留提亮。
 */
export function resolveNativeHdrBoostActive(input: NativeHdrBoostDecisionInput): boolean {
  if (!input.controllerHdrActive) {
    return false;
  }
  const effectiveQn: number = input.activeQualityId > 0
    ? input.activeQualityId
    : input.requestedQualityId;
  if (effectiveQn === 126 && !input.bundleCanPlayDolbyVision) {
    return false;
  }
  const effectiveIsExplicitHdr: boolean = effectiveQn === 125 || effectiveQn === 126;
  return input.hdrPlayEnabled || effectiveIsExplicitHdr;
}

export interface SdrColorCapabilities {
  aiHdrSupported: boolean;
  vpeHardwareSupported: boolean;
}

export function hasAnySdrColorHardwareSupport(caps: SdrColorCapabilities): boolean {
  return caps.aiHdrSupported || caps.vpeHardwareSupported;
}

export function isSdrColorModeSelectable(mode: string, caps: SdrColorCapabilities): boolean {
  const m: string = normalizeSdrFullColorMode(mode);
  if (m === SDR_FULL_COLOR_AI_HDR) {
    return caps.aiHdrSupported;
  }
  if (m === SDR_FULL_COLOR_VPE_BT2020) {
    return caps.vpeHardwareSupported;
  }
  return true;
}

export function sdrColorModeUnavailableReason(mode: string, caps: SdrColorCapabilities): string {
  const m: string = normalizeSdrFullColorMode(mode);
  if (isSdrColorModeSelectable(m, caps)) {
    return '';
  }
  if (m === SDR_FULL_COLOR_AI_HDR) {
    return '当前设备屏幕未支持系统 AI-HDR（需硬件与系统支持 VIDEO_AIHDR）';
  }
  if (m === SDR_FULL_COLOR_VPE_BT2020) {
    return caps.aiHdrSupported
      ? '当前设备不支持硬件 VPE 升转，请直接选择「系统 AI-HDR」'
      : '当前设备系统未开放硬件 VPE SDR 转 BT.2020 管线';
  }
  return '';
}

export function sdrColorOptionBadge(
  mode: string,
  caps: SdrColorCapabilities,
  selectedMode: string = SDR_FULL_COLOR_OFF
): string {
  const m: string = normalizeSdrFullColorMode(mode);
  if (m === SDR_FULL_COLOR_OFF || isSdrColorModeSelectable(m, caps)) {
    return '';
  }
  if (normalizeSdrFullColorMode(selectedMode) === m) {
    return '已同步 · 设备不支持';
  }
  return m === SDR_FULL_COLOR_AI_HDR ? '屏幕未支持' : '设备不支持';
}

export function shouldShowPlayerToolboxSdrColor(
  selectedMode: string,
  caps: SdrColorCapabilities
): boolean {
  return hasAnySdrColorHardwareSupport(caps) || normalizeSdrFullColorMode(selectedMode) !== SDR_FULL_COLOR_OFF;
}

export function sdrFullColorSettingsValueText(
  selectedMode: string,
  caps: SdrColorCapabilities
): string {
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (!hasAnySdrColorHardwareSupport(caps)) {
    return sel === SDR_FULL_COLOR_OFF ? '设备不支持' : '不支持（已回退）';
  }
  if (sel !== SDR_FULL_COLOR_OFF && !isSdrColorModeSelectable(sel, caps)) {
    return sel === SDR_FULL_COLOR_VPE_BT2020 && caps.aiHdrSupported ? '回退 AI-HDR' : '不支持（已回退）';
  }
  return sdrFullColorShortLabel(sel);
}

export function sdrFullColorToolboxStatusHint(
  selectedMode: string,
  effectiveMode: string,
  nativeHdrActive: boolean,
  caps: SdrColorCapabilities,
  videoW: number,
  videoH: number
): string {
  if (nativeHdrActive) {
    return '原生 HDR 优先生效中';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_PENDING) {
    return '系统 AI-HDR 状态待确认';
  }
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (!hasAnySdrColorHardwareSupport(caps)) {
    return sel === SDR_FULL_COLOR_OFF ? '当前设备不支持硬件全彩管线' : '当前设备不支持，已回退关闭';
  }
  const tooLarge: boolean = isVpeResolutionTooLarge(videoW, videoH);
  const tooSmall: boolean = isVpeResolutionTooSmall(videoW, videoH);
  if (sel === SDR_FULL_COLOR_VPE_BT2020) {
    if (!caps.vpeHardwareSupported) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
        return '设备不支持 VPE · AI-HDR 未激活';
      }
      return sdrFullColorStatusHint(selectedMode, effectiveMode, nativeHdrActive);
    }
    if (tooLarge) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
        return '超 3000px 自动回退 AI-HDR';
      }
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
        return '超 3000px 暂停 VPE（系统 AI-HDR 未激活）';
      }
      return '超 3000px 暂停 VPE（\u22643000px 生效）';
    }
    if (tooSmall) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
        return '低于 300px 自动回退 AI-HDR';
      }
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
        return '低于 300px 暂停 VPE（系统 AI-HDR 未激活）';
      }
      return '低于 300px 暂停 VPE（\u2265300px 生效）';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
      return 'VPE 暂不可用 · 当前原生 SDR';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
      return 'VPE 暂不可用 · 已回退 AI-HDR';
    }
    if (effectiveMode === SDR_FULL_COLOR_OFF) {
      return 'VPE 暂不可用 · 已回退原生 SDR';
    }
  }
  if (sel === SDR_FULL_COLOR_AI_HDR && effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE &&
    caps.vpeHardwareSupported) {
    if (tooLarge) {
      return '系统 AI-HDR 未激活（超 3000px 暂无法转 VPE）';
    }
    if (tooSmall) {
      return '系统 AI-HDR 未激活（低于 300px 暂无法转 VPE）';
    }
    return '未生效 · VPE 与 AI-HDR 均未激活';
  }
  return sdrFullColorStatusHint(selectedMode, effectiveMode, nativeHdrActive);
}

/**
 * 判定播放工具箱「SDR 全彩增强」状态文案的语义色档：
 * - `active`：原生 HDR 或当前全彩增强管线（系统 AI-HDR / 硬件 VPE BT.2020）确实处于生效态；
 * - `warn`：用户已开启全彩增强，但当前未能生效（如 VPE 不可用 / AI-HDR 未激活 / 分辨率超界回退原生 SDR）；
 * - `muted`：默认关闭或无增强状态。
 */
export function sdrFullColorToolboxHintTone(
  selectedMode: string,
  effectiveMode: string,
  nativeHdrActive: boolean
): SdrColorStatusTone {
  if (nativeHdrActive ||
    effectiveMode === 'native_hdr' ||
    effectiveMode === SDR_FULL_COLOR_AI_HDR ||
    effectiveMode === SDR_FULL_COLOR_VPE_BT2020) {
    return 'active';
  }
  if (normalizeSdrFullColorMode(selectedMode) === SDR_FULL_COLOR_OFF) {
    return 'muted';
  }
  return 'warn';
}

/**
 * 生成播放工具箱「SDR 全彩增强」胶囊下方的补充说明：
 * - 正常关闭、原生 HDR 优先或所选模式直接生效时返回空串，保持面板简洁；
 * - 仅在发生回退、未激活或自动桥接时输出 1 句清晰白话，明确告知用户「当前是否已增强 / 为何未生效 / 可尝试的操作」，
 *   彻底消除「已选 VPE BT.2020 却仅见红字提示系统 AI-HDR 未激活」的理解歧义。
 */
export function sdrFullColorToolboxExplainNote(
  selectedMode: string,
  effectiveMode: string,
  nativeHdrActive: boolean,
  caps: SdrColorCapabilities,
  videoW: number,
  videoH: number,
  isLive: boolean = false,
  sysAiHdrEnabled: boolean | null = null
): string {
  if (nativeHdrActive || effectiveMode === 'native_hdr') {
    return '';
  }
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (sel === SDR_FULL_COLOR_OFF) {
    return '';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_PENDING) {
    return '正在确认系统 AI-HDR 状态，暂时保持原生 SDR。';
  }
  const streamWord: string = isLive ? '直播流' : '视频';
  if (!hasAnySdrColorHardwareSupport(caps)) {
    return '当前设备未开放 SDR 硬件全彩管线，当前以原生 SDR 播放（未增强；原生 HDR 视频不受影响）。';
  }
  const tooLarge: boolean = isVpeResolutionTooLarge(videoW, videoH);
  const tooSmall: boolean = isVpeResolutionTooSmall(videoW, videoH);
  if (sel === SDR_FULL_COLOR_AI_HDR) {
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
      return '';
    }
    if (effectiveMode === SDR_FULL_COLOR_VPE_BT2020) {
      if (sysAiHdrEnabled === true) {
        return '系统 AI-HDR 已开启，当前视频已自动桥接硬件 VPE BT.2020 实时增强。';
      }
      return '系统侧未激活 AI-HDR，已自动桥接硬件 VPE BT.2020 实时增强。';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
      if (sysAiHdrEnabled === true) {
        if (caps.vpeHardwareSupported && tooLarge) {
          return '当前' + streamWord + '分辨率超 3000px，VPE 自动桥接不适用，当前以原生 SDR 播放（未增强）；可切换清晰度重试。';
        }
        if (caps.vpeHardwareSupported && tooSmall) {
          return '当前' + streamWord + '分辨率低于 300px，VPE 自动桥接不适用，当前以原生 SDR 播放（未增强）。';
        }
        if (caps.vpeHardwareSupported) {
          return '系统 AI-HDR 请求未在当前' + streamWord + '生效，自动桥接硬件 VPE 亦未能生效，当前以原生 SDR 播放（未增强）；可切换清晰度重试。';
        }
        return '系统 AI-HDR 请求未在当前' + streamWord + '生效，当前以原生 SDR 播放（未增强）。';
      }
      if (caps.vpeHardwareSupported && tooLarge) {
        return '系统 AI-HDR 未激活，且当前' + streamWord + '分辨率超 3000px 暂无法转 VPE，当前以原生 SDR 播放（未增强）；可在系统「显示和亮度」检查画质增强开关。';
      }
      if (caps.vpeHardwareSupported && tooSmall) {
        return '系统 AI-HDR 未激活，且当前' + streamWord + '分辨率低于 300px 暂无法转 VPE，当前以原生 SDR 播放（未增强）。';
      }
      if (caps.vpeHardwareSupported) {
        return '系统 AI-HDR 未激活，自动桥接硬件 VPE 亦未能生效，当前以原生 SDR 播放（未增强）；可切换清晰度重试或在系统「显示和亮度」检查画质增强开关。';
      }
      return '系统 AI-HDR 暂未激活，当前以原生 SDR 播放（未增强）；请在系统「显示和亮度」检查画质增强开关。';
    }
    return '当前设备暂不支持系统 AI-HDR，当前以原生 SDR 播放（未增强）。';
  }
  if (sel === SDR_FULL_COLOR_VPE_BT2020) {
    if (effectiveMode === SDR_FULL_COLOR_VPE_BT2020) {
      return '';
    }
    if (!caps.vpeHardwareSupported) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
        return '当前设备不支持硬件 VPE 升转，已自动回退系统 AI-HDR 生效。';
      }
      return '当前设备不支持硬件 VPE 升转，且系统 AI-HDR 未激活，当前以原生 SDR 播放（未增强）。';
    }
    if (tooLarge) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
        return '当前' + streamWord + '分辨率超 3000px，已暂停 VPE 并自动回退系统 AI-HDR 生效。';
      }
      return '当前' + streamWord + '分辨率超 3000px 暂不支持 VPE（仅 \u22643000px 生效），当前以原生 SDR 播放（未增强）。';
    }
    if (tooSmall) {
      if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
        return '当前' + streamWord + '分辨率低于 300px，已暂停 VPE 并自动回退系统 AI-HDR 生效。';
      }
      return '当前' + streamWord + '分辨率低于 300px 暂不支持 VPE（需 \u2265300px 生效），当前以原生 SDR 播放（未增强）。';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
      return '当前' + streamWord + '未能启用硬件 VPE 升转，已自动回退系统 AI-HDR 生效。';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
      return '当前' + streamWord + '或设备未能启用硬件 VPE 升转，回退系统 AI-HDR 亦未激活，当前以原生 SDR 播放（未增强）；可切换清晰度或点「VPE BT.2020」重试，或在系统「显示和亮度」检查画质增强开关。';
    }
    return '当前' + streamWord + '或设备未能启用硬件 VPE 升转，当前以原生 SDR 播放（未增强）；可切换清晰度或点「VPE BT.2020」重试。';
  }
  return '';
}

export function normalizeSdrFullColorMode(raw: string): string {
  if (raw === SDR_FULL_COLOR_AI_HDR || raw === SDR_FULL_COLOR_VPE_BT2020) {
    return raw;
  }
  return SDR_FULL_COLOR_OFF;
}

export function resolveScopedSdrColorMode(rawMode: string, scopeEnabled: boolean): string {
  if (!scopeEnabled) {
    return SDR_FULL_COLOR_OFF;
  }
  return normalizeSdrFullColorMode(rawMode);
}

export function pureColorPlanEqual(a: PureColorPlan, b: PureColorPlan): boolean {
  return a.surfaceKind === b.surfaceKind &&
    a.hdrBrightness === b.hdrBrightness &&
    a.hdrKind === b.hdrKind &&
    a.wantWideGamut === b.wantWideGamut &&
    a.effectiveMode === b.effectiveMode;
}

export function sdrFullColorShortLabel(mode: string): string {
  const m: string = normalizeSdrFullColorMode(mode);
  if (m === SDR_FULL_COLOR_AI_HDR) {
    return '系统 AI-HDR';
  }
  if (m === SDR_FULL_COLOR_VPE_BT2020) {
    return 'VPE BT.2020';
  }
  return '关闭';
}

export function sdrFullColorStatusHint(
  selectedMode: string,
  effectiveMode: string,
  nativeHdrActive: boolean
): string {
  if (nativeHdrActive) {
    return '原生 HDR 优先生效中';
  }
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (sel === SDR_FULL_COLOR_OFF) {
    return '默认关闭 · 原生 SDR';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_PENDING) {
    return '系统 AI-HDR 状态待确认';
  }
  if (sel === SDR_FULL_COLOR_AI_HDR && effectiveMode === SDR_FULL_COLOR_VPE_BT2020) {
    return '系统 AI-HDR 未激活 · 已切 VPE BT.2020';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
    if (sel === SDR_FULL_COLOR_VPE_BT2020) {
      return 'VPE 暂不可用 · 当前原生 SDR';
    }
    return '系统 AI-HDR 未激活（请检查系统画质增强开关）';
  }
  if (effectiveMode !== '' && effectiveMode !== sel && effectiveMode !== 'native_hdr') {
    return '当前回退：' + sdrFullColorShortLabel(effectiveMode);
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
    return '已请求系统 AI-HDR 提亮';
  }
  return '已生效：' + sdrFullColorShortLabel(sel);
}

export function formatSdrColorApplyToast(
  selectedMode: string,
  effectiveMode: string,
  nativeHdrActive: boolean
): string {
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (sel === SDR_FULL_COLOR_OFF) {
    return '已关闭全彩视频增强';
  }
  if (nativeHdrActive) {
    return '已保存设置（当前为原生 HDR，保持原生画质）';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_PENDING) {
    return '已保存设置，正在确认系统 AI-HDR 状态';
  }
  if (sel === SDR_FULL_COLOR_AI_HDR && effectiveMode === SDR_FULL_COLOR_VPE_BT2020) {
    return '系统 AI-HDR 未激活，已自动切换硬件 VPE BT.2020 升转';
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
    if (sel === SDR_FULL_COLOR_VPE_BT2020) {
      return '当前画面暂不支持 VPE 升转，且系统 AI-HDR 未激活，已保持原生 SDR';
    }
    return '已保存设置，系统 AI-HDR 未激活，当前保持原生 SDR';
  }
  if (effectiveMode !== sel) {
    return '当前视频/设备不支持所选管线，已自动回退：' + sdrFullColorShortLabel(effectiveMode);
  }
  if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
    return '已请求系统 AI-HDR 提亮';
  }
  return '已开启全彩增强：' + sdrFullColorShortLabel(sel);
}

export function formatSdrColorFallbackToast(
  failedKind: 'vpe',
  effectiveMode: string
): string {
  if (failedKind === 'vpe') {
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR_PENDING) {
      return '硬件 VPE 升转不可用，正在确认系统 AI-HDR 状态';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR) {
      return '硬件 VPE 升转不可用，已回退系统 AI-HDR';
    }
    if (effectiveMode === SDR_FULL_COLOR_AI_HDR_INACTIVE) {
      return '硬件 VPE 升转不可用，当前保持原生 SDR（AI-HDR 需系统侧开启）';
    }
    return '硬件 VPE 升转不可用，已回退原生画面';
  }
  return '硬件 VPE 升转不可用，已回退原生画面';
}

/**
 * 判断当前视频宽高是否仍为未收到播放器真实分辨率前的占位宽高比（0 / 16×9 / 9×16）：
 * - 点播/直播/小窗默认以 16×9 初始化、Story 默认以 9×16 初始化；
 * - 若把占位值当成真实像素边长（< 300px）拦截 VPE，会导致冷启先挂直连 Surface 起播、
 *   待首帧 onVideoSize 到达后再在解码中途强行热切 VPE Surface，诱发直播流 VPE 报错回退与画面闪黑。
 */
export function isPlaceholderVideoDimensions(videoW: number, videoH: number): boolean {
  if (!Number.isFinite(videoW) || !Number.isFinite(videoH) || videoW <= 0 || videoH <= 0) {
    return true;
  }
  return (videoW === 16 && videoH === 9) || (videoW === 9 && videoH === 16);
}

export function isVpeResolutionTooSmall(videoW: number, videoH: number): boolean {
  if (isPlaceholderVideoDimensions(videoW, videoH)) {
    return false;
  }
  return videoW < VPE_SDR2HDR_MIN_EDGE || videoH < VPE_SDR2HDR_MIN_EDGE;
}

export function isVpeResolutionTooLarge(videoW: number, videoH: number): boolean {
  if (isPlaceholderVideoDimensions(videoW, videoH)) {
    return false;
  }
  return videoW > VPE_SDR2HDR_MAX_EDGE || videoH > VPE_SDR2HDR_MAX_EDGE;
}

export function isVpeResolutionEligible(videoW: number, videoH: number): boolean {
  if (isPlaceholderVideoDimensions(videoW, videoH)) {
    return true;
  }
  return videoW >= VPE_SDR2HDR_MIN_EDGE &&
    videoW <= VPE_SDR2HDR_MAX_EDGE &&
    videoH >= VPE_SDR2HDR_MIN_EDGE &&
    videoH <= VPE_SDR2HDR_MAX_EDGE;
}

/**
 * 判断当前视频舞台是否处于活跃 HDR / 广色域升转输出态，需绕开视频上方实时模糊与 ImmersiveMaterial：
 * - OpenHarmony RenderService 的 `RSUniHwcVisitor::IsHveBlurFilterEnabled()` 对任意非 `NO_HDR` 视频图层直接返回 false；
 *   一旦视频上方叠加 `backgroundEffect` 或 `systemMaterial(ImmersiveMaterial)` 即触发 `DISABLED_BY_FLITER_RECT`，
 *   迫使 4K/60fps HDR 视频退出 HWC 硬件直通并退化为全帧 GPU UniRender 色彩转换合成；
 * - 仅在活跃 HDR / AI-HDR / VPE BT.2020 输出期回退为高对比半透暗底（零模糊采样），SDR 播放保持原有沉浸光感视觉不变。
 */
export function shouldBypassVideoStageBlurForHdr(
  nativeHdrActive: boolean,
  effectiveColorMode: string
): boolean {
  return nativeHdrActive ||
    effectiveColorMode === 'native_hdr' ||
    effectiveColorMode === SDR_FULL_COLOR_AI_HDR ||
    effectiveColorMode === SDR_FULL_COLOR_VPE_BT2020;
}

// 仅确认可用时向同一块 Surface 下发 AIHDR。待定和失效时必须撤销旧属性，
// 否则系统恢复后 ArkUI 可能合并两次相同的亮度请求。
function directAiHdrPlan(ready: boolean, pending: boolean): PureColorPlan {
  const active: boolean = ready && !pending;
  return {
    surfaceKind: 'direct',
    hdrBrightness: active ? 1.0 : 0.0,
    hdrKind: active ? 'aihdr' : 'default',
    wantWideGamut: false,
    effectiveMode: pending ? SDR_FULL_COLOR_AI_HDR_PENDING :
      (active ? SDR_FULL_COLOR_AI_HDR : SDR_FULL_COLOR_AI_HDR_INACTIVE)
  };
}

/**
 * 决策当前视频舞台的色彩增强与 HDR 亮度方案：
 * - 自绘制 `XComponent(SURFACE)`（AVPlayer 硬解 / 硬件 VPE）由 RenderService 直接从视频 SurfaceBuffer 读取
 *   BT.2020 PQ/HLG 色彩空间与 HDR 元数据走 HWC 硬件直通（`UpdateColorSpaceWithMetadata`），无需将 App 主窗口提升为
 *   `window.ColorSpace.WIDE_GAMUT`；
 * - 历史对主窗口调用 `WIDE_GAMUT`（DISPLAY_P3）会触发 RenderService `EnablescRGBForP3AndUiFirst` / `NeedBackToFP16`，
 *   导致每次弹幕/进度条等 UI 重绘均强制分配全屏 64-bit `RGBA_F16` 离屏缓冲并执行双 Pass GPU 合成，使 HDR 播放 GPU 占用翻倍；
 * - 因此所有自绘制视频舞台路径统一返回 `wantWideGamut: false`，同时完整保留 `hdrBrightness(1.0, hdrType)` 峰值提亮与原生广色域输出。
 */
export function resolvePureColorPlan(input: PureColorPlanInput): PureColorPlan {
  if (input.audioOnly || input.vrActive) {
    return {
      surfaceKind: 'direct',
      hdrBrightness: input.nativeHdrActive ? 1.0 : 0.0,
      hdrKind: 'default',
      wantWideGamut: false,
      effectiveMode: input.nativeHdrActive ? 'native_hdr' : SDR_FULL_COLOR_OFF
    };
  }
  if (input.nativeHdrActive) {
    return {
      surfaceKind: 'direct',
      hdrBrightness: 1.0,
      hdrKind: 'default',
      wantWideGamut: false,
      effectiveMode: 'native_hdr'
    };
  }

  const mode: string = normalizeSdrFullColorMode(input.rawMode);
  const aiHdrNativeReady: boolean = input.aiHdrNativeReady !== false;

  if (mode === SDR_FULL_COLOR_AI_HDR) {
    if (input.aiHdrSupported) {
      if (aiHdrNativeReady || input.aiHdrPending) {
        return directAiHdrPlan(aiHdrNativeReady, input.aiHdrPending === true);
      }
      if (!input.vpeRuntimeFailed && input.vpeHardwareSupported && isVpeResolutionEligible(input.videoW, input.videoH)) {
        return {
          surfaceKind: 'vpe',
          hdrBrightness: 1.0,
          hdrKind: 'default',
          wantWideGamut: false,
          effectiveMode: SDR_FULL_COLOR_VPE_BT2020
        };
      }
      return directAiHdrPlan(false, false);
    }
    return {
      surfaceKind: 'direct',
      hdrBrightness: 0.0,
      hdrKind: 'default',
      wantWideGamut: false,
      effectiveMode: SDR_FULL_COLOR_OFF
    };
  }

  if (mode === SDR_FULL_COLOR_VPE_BT2020) {
    if (!input.vpeRuntimeFailed && input.vpeHardwareSupported && isVpeResolutionEligible(input.videoW, input.videoH)) {
      return {
        surfaceKind: 'vpe',
        hdrBrightness: 1.0,
        hdrKind: 'default',
        wantWideGamut: false,
        effectiveMode: SDR_FULL_COLOR_VPE_BT2020
      };
    }
    if (input.aiHdrSupported) {
      return directAiHdrPlan(aiHdrNativeReady, input.aiHdrPending === true);
    }
    return {
      surfaceKind: 'direct',
      hdrBrightness: 0.0,
      hdrKind: 'default',
      wantWideGamut: false,
      effectiveMode: SDR_FULL_COLOR_OFF
    };
  }

  return {
    surfaceKind: 'direct',
    hdrBrightness: 0.0,
    hdrKind: 'default',
    wantWideGamut: false,
    effectiveMode: SDR_FULL_COLOR_OFF
  };
}
