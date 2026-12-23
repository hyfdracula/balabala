/**
 * 播放页全屏清晰度自动切换与无变更免重载纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一收口首播/切集/全屏进退的目标清晰度解析（含杜比视界 126 -> 125 -> 120 降级与 HDR 120 -> 125 一致性）；
 * - 切入/退出全屏前先基于当前 streamBundle 实际可播轨道预测最终落点画质，若片源或账号上限与当前画质一致则直接免切，
 *   避免全屏切换触发无效网络请求、AVPlayer 重建卡顿、转圈缓冲与重复降级提示；
 * - 为 switchQuality 提供无变更免重建闸门，确保即使在流元信息延迟到达或手动点选受限清晰度时也不打断当前播放。
 */

import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { isDolbyVisionQuality, isHdrQuality } from '../../core/api/BiliApiJson';
import {
  DOLBY_VISION_MODE_COMPAT,
  canBundlePlayDolbyVision,
  isDolbyVisionTrackPlayable
} from '../../core/player/DolbyVisionPolicy';
import { PlaybackTransport } from '../../core/player/PlaybackTransport';

export interface SessionQualityPolicyInput {
  isFullscreen: boolean;
  isCellular: boolean;
  wifiQuality: number;
  cellularQuality: number;
  fullscreenQuality: number;
  hdrPlayEnabled: boolean;
  dvSupported: boolean;
  hdrSupported: boolean;
  smoothPriority: string;
  dolbyVisionMode?: string;
}

export interface EffectiveQualityResolveOptions {
  preferVideoCodec: string;
  allowAutoHdr: boolean;
  hdrPlayEnabled: boolean;
  dvSupported: boolean;
  hdrSupported: boolean;
  exactQuality: boolean;
  dolbyVisionMode?: string;
}

export interface FullscreenQualityPlanInput {
  enteringFullscreen: boolean;
  isLive: boolean;
  audioOnlyMode: boolean;
  hasActiveMedia: boolean;
  currentQuality: number;
  portraitQualityBeforeFs: number;
  fullscreenQualitySetting: number;
  bundle: PlayStreamBundle | null;
  preferVideoCodec: string;
  hdrPlayEnabled: boolean;
  dvSupported: boolean;
  hdrSupported: boolean;
  isCellular: boolean;
  smoothPriority: string;
  dolbyVisionMode?: string;
}

export interface FullscreenQualitySwitchPlan {
  shouldSwitch: boolean;
  targetQn: number;
  rememberPortraitQn: number;
  skippedBecauseMatched: boolean;
}

export interface SwitchQualityNoOpInput {
  requestedQn: number;
  currentQuality: number;
  audioOnlyMode: boolean;
  forceResync: boolean;
  actualResolutionMatched: boolean;
  hasPlayError: boolean;
  bundle: PlayStreamBundle;
  preferVideoCodec: string;
  allowAutoHdr: boolean;
  hdrPlayEnabled: boolean;
  dvSupported: boolean;
  hdrSupported: boolean;
  exactQuality: boolean;
  dolbyVisionMode?: string;
}

export interface SwitchQualityNoOpDecision {
  skipRebuild: boolean;
  resolvedQn: number;
}

/**
 * 归一化全屏目标画质：
 * - 不支持杜比视界时严格遵循 126 -> 125 (HDR 真彩) -> 120 (4K SDR) 顺延；
 * - Wi-Fi + HDR 屏 + 开启 HDR 播放 + 非流畅优先时，4K (120) 与竖屏一致优先对齐 125 (HDR 真彩)，
 *   防止竖屏已播 125 而切入全屏被误降回 120 SDR。
 */
export function resolveFullscreenDesiredQuality(
  rawQn: number,
  hdrPlayEnabled: boolean,
  dvSupported: boolean,
  hdrSupported: boolean,
  isCellular: boolean = false,
  smoothPriority: string = 'auto',
  allowDv126: boolean = false
): number {
  if (rawQn <= 0) {
    return 0;
  }
  if (isDolbyVisionQuality(rawQn) && !dvSupported && !allowDv126) {
    return (hdrPlayEnabled && hdrSupported) ? 125 : 120;
  }
  if (!isCellular && hdrPlayEnabled && hdrSupported && smoothPriority !== 'on' && rawQn === 120) {
    return 125;
  }
  return rawQn;
}

/** 统一计算新会话/首播的首选清晰度（保留 126 供首播 playBundle 执行杜比降级日志与提示，并对齐 HDR 120 -> 125） */
export function resolveSessionPreferredQuality(input: SessionQualityPolicyInput): number {
  let qn: number = (input.isFullscreen && input.fullscreenQuality > 0)
    ? input.fullscreenQuality
    : (input.isCellular ? input.cellularQuality : input.wifiQuality);
  if (!input.isCellular && input.hdrPlayEnabled && input.hdrSupported && input.smoothPriority !== 'on' && qn === 120) {
    qn = 125;
  }
  return qn;
}

/** 基于 PlayStreamBundle 中真实可播轨道预测 AVPlayer 最终会选中的画质档位 ID（0 表示尚无轨道信息） */
export function resolveEffectiveTrackQualityFromBundle(
  bundle: PlayStreamBundle | null,
  targetQn: number,
  options: EffectiveQualityResolveOptions
): number {
  if (bundle === null || targetQn <= 0) {
    return 0;
  }
  const dvMode: string = options.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
  if (bundle.dashVideos.length > 0) {
    const picked: VideoStreamTrack = PlaybackTransport.pickBestVideoTrack(
      bundle.dashVideos,
      targetQn,
      options.preferVideoCodec,
      options.allowAutoHdr,
      options.hdrPlayEnabled,
      options.exactQuality,
      options.dvSupported,
      options.hdrSupported,
      dvMode
    );
    if (!isDolbyVisionTrackPlayable(picked, options.dvSupported, dvMode)) {
      return Math.min(targetQn, 64);
    }
    return picked.id;
  }
  if (bundle.acceptQuality.length > 0) {
    const allowDv126: boolean = canBundlePlayDolbyVision(bundle, options.dvSupported, dvMode);
    const effectiveTarget: number = (isDolbyVisionQuality(targetQn) && !options.dvSupported && !allowDv126)
      ? ((options.hdrPlayEnabled && options.hdrSupported) ? 125 : 120)
      : targetQn;
    const avoidHdr: boolean = !options.hdrPlayEnabled && !isHdrQuality(effectiveTarget);
    let bestUnder: number = 0;
    let lowestAny: number = 0;
    for (let i = 0; i < bundle.acceptQuality.length; i++) {
      const q: number = bundle.acceptQuality[i];
      if (q <= 0) {
        continue;
      }
      if (!options.dvSupported && !allowDv126 && isDolbyVisionQuality(q)) {
        continue;
      }
      if (avoidHdr && isHdrQuality(q)) {
        continue;
      }
      if (q <= effectiveTarget && q > bestUnder) {
        bestUnder = q;
      }
      if (lowestAny === 0 || q < lowestAny) {
        lowestAny = q;
      }
    }
    if (bestUnder > 0) {
      return bestUnder;
    }
    if (lowestAny > 0) {
      return lowestAny;
    }
  }
  return 0;
}

/** 规划全屏进入/退出时是否需要切换画质以及最终应切换的目标档位 */
export function planFullscreenQualitySwitch(input: FullscreenQualityPlanInput): FullscreenQualitySwitchPlan {
  if (input.isLive || input.audioOnlyMode || !input.hasActiveMedia) {
    return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: false };
  }
  if (input.enteringFullscreen) {
    if (input.fullscreenQualitySetting <= 0) {
      return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: false };
    }
    const dvMode: string = input.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
    const allowDv126: boolean = canBundlePlayDolbyVision(input.bundle, input.dvSupported, dvMode);
    const allowAutoHdr: boolean = !input.isCellular && input.hdrPlayEnabled &&
      input.hdrSupported && input.smoothPriority !== 'on';
    const desiredQn: number = resolveFullscreenDesiredQuality(
      input.fullscreenQualitySetting,
      input.hdrPlayEnabled,
      input.dvSupported,
      input.hdrSupported,
      input.isCellular,
      input.smoothPriority,
      allowDv126
    );
    if (desiredQn <= 0) {
      return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: false };
    }
    const effectiveQn: number = resolveEffectiveTrackQualityFromBundle(input.bundle, desiredQn, {
      preferVideoCodec: input.preferVideoCodec,
      allowAutoHdr: allowAutoHdr,
      hdrPlayEnabled: input.hdrPlayEnabled,
      dvSupported: input.dvSupported,
      hdrSupported: input.hdrSupported,
      exactQuality: false,
      dolbyVisionMode: dvMode
    });
    const resolvedTarget: number = effectiveQn > 0 ? effectiveQn : desiredQn;
    if (resolvedTarget === input.currentQuality) {
      return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: true };
    }
    return {
      shouldSwitch: true,
      targetQn: resolvedTarget,
      rememberPortraitQn: input.currentQuality,
      skippedBecauseMatched: false
    };
  }

  // 退出全屏：仅当进入全屏前记录过独立竖屏画质且目标确实不同于当前画质时才回切
  if (input.portraitQualityBeforeFs <= 0) {
    return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: false };
  }
  const effectiveRestoreQn: number = resolveEffectiveTrackQualityFromBundle(
    input.bundle,
    input.portraitQualityBeforeFs,
    {
      preferVideoCodec: input.preferVideoCodec,
      allowAutoHdr: false,
      hdrPlayEnabled: input.hdrPlayEnabled,
      dvSupported: input.dvSupported,
      hdrSupported: input.hdrSupported,
      exactQuality: true,
      dolbyVisionMode: input.dolbyVisionMode
    }
  );
  const resolvedRestore: number = effectiveRestoreQn > 0 ? effectiveRestoreQn : input.portraitQualityBeforeFs;
  if (resolvedRestore === input.currentQuality) {
    return { shouldSwitch: false, targetQn: 0, rememberPortraitQn: 0, skippedBecauseMatched: true };
  }
  return {
    shouldSwitch: true,
    targetQn: resolvedRestore,
    rememberPortraitQn: 0,
    skippedBecauseMatched: false
  };
}

/** 切换画质底层兜底闸门：若拉到的轨道落点与当前在播画质完全一致且解码正常，禁止重建 AVPlayer */
export function evaluateSwitchQualityNoOp(input: SwitchQualityNoOpInput): SwitchQualityNoOpDecision {
  const effectiveQn: number = resolveEffectiveTrackQualityFromBundle(input.bundle, input.requestedQn, {
    preferVideoCodec: input.preferVideoCodec,
    allowAutoHdr: input.allowAutoHdr,
    hdrPlayEnabled: input.hdrPlayEnabled,
    dvSupported: input.dvSupported,
    hdrSupported: input.hdrSupported,
    exactQuality: input.exactQuality,
    dolbyVisionMode: input.dolbyVisionMode
  });
  const resolvedQn: number = effectiveQn > 0 ? effectiveQn : input.requestedQn;
  if (!input.forceResync && !input.audioOnlyMode && !input.hasPlayError &&
    input.actualResolutionMatched && effectiveQn > 0 && effectiveQn === input.currentQuality) {
    return { skipRebuild: true, resolvedQn: effectiveQn };
  }
  return { skipRebuild: false, resolvedQn: resolvedQn };
}
