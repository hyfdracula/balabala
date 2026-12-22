/**
 * SDR 全彩视频增强纯逻辑规则模块（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * - 统一管理 3 档增强模式（off / ai_hdr / vpe_bt2020）、VPE 分辨率边界（300..3000）
 *   与安全回退决策树（原生 HDR 优先、VR/纯音频隔离、VPE 超 4K/失败自动回退 AI-HDR 或原 SDR）；
 * - 历史已下线的 `gl_vivid` 配置在归一化时自动安全回退为 `off`。
 */

export const SDR_FULL_COLOR_OFF: string = 'off';
export const SDR_FULL_COLOR_AI_HDR: string = 'ai_hdr';
export const SDR_FULL_COLOR_VPE_BT2020: string = 'vpe_bt2020';

export const SDR_FULL_COLOR_MODES: string[] = [
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_VPE_BT2020
];

export const VPE_SDR2HDR_MIN_EDGE: number = 300;
export const VPE_SDR2HDR_MAX_EDGE: number = 3000;

export type ColorSurfaceKind = 'direct' | 'vpe';
export type ColorHdrKind = 'default' | 'aihdr';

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
}

export interface PureColorPlan {
  surfaceKind: ColorSurfaceKind;
  hdrBrightness: number;
  hdrKind: ColorHdrKind;
  wantWideGamut: boolean;
  effectiveMode: string; // 'native_hdr' | 'ai_hdr' | 'vpe_bt2020' | 'off'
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
  const sel: string = normalizeSdrFullColorMode(selectedMode);
  if (!hasAnySdrColorHardwareSupport(caps)) {
    return sel === SDR_FULL_COLOR_OFF ? '当前设备不支持硬件全彩管线' : '当前设备不支持，已回退关闭';
  }
  if (sel === SDR_FULL_COLOR_VPE_BT2020 && caps.vpeHardwareSupported && !isVpeResolutionEligible(videoW, videoH)) {
    return effectiveMode === SDR_FULL_COLOR_AI_HDR
      ? '超 3000px 自动回退 AI-HDR'
      : '超 3000px 暂停 VPE（≤3000px 生效）';
  }
  return sdrFullColorStatusHint(selectedMode, effectiveMode, nativeHdrActive);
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
  if (effectiveMode !== '' && effectiveMode !== sel && effectiveMode !== 'native_hdr') {
    return '当前回退：' + sdrFullColorShortLabel(effectiveMode);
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
  if (effectiveMode !== sel) {
    return '当前视频/设备不支持所选管线，已自动回退：' + sdrFullColorShortLabel(effectiveMode);
  }
  return '已开启全彩增强：' + sdrFullColorShortLabel(sel);
}

export function formatSdrColorFallbackToast(
  failedKind: 'vpe',
  effectiveMode: string
): string {
  if (failedKind === 'vpe') {
    return effectiveMode === SDR_FULL_COLOR_AI_HDR
      ? '硬件 VPE 升转不可用，已回退系统 AI-HDR'
      : '硬件 VPE 升转不可用，已回退原生画面';
  }
  return '硬件 VPE 升转不可用，已回退原生画面';
}

export function isVpeResolutionEligible(videoW: number, videoH: number): boolean {
  if (videoW <= 0 || videoH <= 0) {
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

  if (mode === SDR_FULL_COLOR_AI_HDR) {
    if (input.aiHdrSupported) {
      return {
        surfaceKind: 'direct',
        hdrBrightness: 1.0,
        hdrKind: 'aihdr',
        wantWideGamut: false,
        effectiveMode: SDR_FULL_COLOR_AI_HDR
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
      return {
        surfaceKind: 'direct',
        hdrBrightness: 1.0,
        hdrKind: 'aihdr',
        wantWideGamut: false,
        effectiveMode: SDR_FULL_COLOR_AI_HDR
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

  return {
    surfaceKind: 'direct',
    hdrBrightness: 0.0,
    hdrKind: 'default',
    wantWideGamut: false,
    effectiveMode: SDR_FULL_COLOR_OFF
  };
}
