/**
 * 鸿蒙 API 26 运行期桌面图标实时解析器与冷启动一次消费状态机：
 * - 优先在 EntryAbility 加载 pages/Index 前同步解析当前桌面图标位图，确保首帧零闪烁呈现；
 * - 支持两种桌面自定义来源：
 *   1) 应用内「设置 -> 应用图标」通过 bundleManager.setAlternateIcon 切换的 60 款原生分层图标；
 *   2) 系统「主题」或桌面自定义图标包覆盖后的主题分层/单层图标（resourceManager.getDrawableDescriptor type=1 + hdsDrawable）；
 * - 同时在冷启动后台静默反查 BMS getAlternateIcons 校准本地持久化状态，并在动画结束后释放临时 PixelMap 零泄漏。
 */
import { bundleManager, common } from '@kit.AbilityKit';
import { DrawableDescriptor, LayeredDrawableDescriptor } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { resourceManager } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { hdsDrawable } from '@kit.UIDesignKit';
import { AppCtx } from './AppCtx';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { resolveRuntimeBundleName } from './StartupResiliencePolicy';
import {
  classifyIconCornerMask,
  computeIconCornerProbeInset,
  IconCornerAlphaSample,
  IconCornerMaskVerdict,
  LaunchIconSourcePlan,
  LaunchSplashIconMode,
  normalizeLaunchSplashIconMode,
  resolveLaunchIconSourcePlan,
  shouldShowColdLaunchSplash,
  shouldUseHdsBorderForLaunchIcon
} from './LaunchSplashPolicy';

const TAG: string = 'LaunchIconRes';

export type ResolvedLaunchIconSourceKind =
  | 'theme_hds_layered'
  | 'theme_hds_single'
  | 'theme_drawable_raw'
  | 'alternate_hds_layered'
  | 'alternate_drawable_raw'
  | 'default_layers'
  | 'fallback_layers';

export interface PreparedLaunchSplashIcon {
  pixelMap: image.PixelMap | null;
  usesSystemMask: boolean;
  fallbackStyleId: string;
  fallbackBgId: string;
  isLightBg: boolean;
  iconName: string;
  sourceKind: ResolvedLaunchIconSourceKind;
  isPreview: boolean;
}

interface FinalizedIconPixelMap {
  pixelMap: image.PixelMap;
  usesSystemMask: boolean;
  reMasked: boolean;
  verdict: IconCornerMaskVerdict | 'unknown';
}

let coldLaunchConsumed: boolean = false;
let pendingColdLaunchIcon: PreparedLaunchSplashIcon | null = null;

function safeReleasePixelMap(pm: image.PixelMap | null | undefined): void {
  if (pm === null || pm === undefined) {
    return;
  }
  try {
    void pm.release();
  } catch (_e) {
  }
}

export function releaseLaunchSplashIcon(icon: PreparedLaunchSplashIcon | null | undefined): void {
  if (icon === null || icon === undefined) {
    return;
  }
  safeReleasePixelMap(icon.pixelMap);
  icon.pixelMap = null;
}

function resolveEffectiveBundleName(ctx: common.Context | null): string {
  try {
    if (ctx !== null && ctx.applicationInfo !== undefined && typeof ctx.applicationInfo.name === 'string' &&
      ctx.applicationInfo.name.trim() !== '') {
      return resolveRuntimeBundleName(ctx.applicationInfo.name);
    }
  } catch (_e) {
  }
  return resolveRuntimeBundleName(AppCtx.bundleName());
}

function tryProcessLayeredWithHds(
  bundleName: string,
  desc: LayeredDrawableDescriptor,
  sizeVp: number,
  hasBorder: boolean
): image.PixelMap | null {
  try {
    return hdsDrawable.getHdsLayeredIcon(bundleName, desc, sizeVp, hasBorder);
  } catch (e) {
    const be = e as BusinessError;
    hilog.warn(0x0000, TAG, 'hdsDrawable.getHdsLayeredIcon err=%{public}d %{public}s',
      be.code ?? -1, be.message ?? '');
    return null;
  }
}

function readSingleCornerAlpha(pm: image.PixelMap, x: number, y: number, buf: ArrayBuffer): number {
  const area: image.PositionArea = {
    pixels: buf,
    offset: 0,
    stride: 4,
    region: {
      size: { width: 1, height: 1 },
      x: x,
      y: y
    }
  };
  pm.readPixelsSync(area);
  const bytes: Uint8Array = new Uint8Array(buf);
  return bytes[3];
}

function sampleIconCornerAlpha(pm: image.PixelMap): IconCornerAlphaSample | null {
  try {
    const info: image.ImageInfo = pm.getImageInfoSync();
    const w: number = info.size.width;
    const h: number = info.size.height;
    if (w <= 0 || h <= 0) {
      return null;
    }
    if (info.alphaType === image.AlphaType.OPAQUE) {
      return {
        width: w,
        height: h,
        topLeftAlpha: 255,
        topRightAlpha: 255,
        bottomLeftAlpha: 255,
        bottomRightAlpha: 255
      };
    }
    const dx: number = computeIconCornerProbeInset(w);
    const dy: number = computeIconCornerProbeInset(h);
    const xRight: number = Math.max(0, w - 1 - dx);
    const yBottom: number = Math.max(0, h - 1 - dy);
    const buf: ArrayBuffer = new ArrayBuffer(4);
    const tl: number = readSingleCornerAlpha(pm, dx, dy, buf);
    const tr: number = readSingleCornerAlpha(pm, xRight, dy, buf);
    const bl: number = readSingleCornerAlpha(pm, dx, yBottom, buf);
    const br: number = readSingleCornerAlpha(pm, xRight, yBottom, buf);
    return {
      width: w,
      height: h,
      topLeftAlpha: tl,
      topRightAlpha: tr,
      bottomLeftAlpha: bl,
      bottomRightAlpha: br
    };
  } catch (_e) {
    return null;
  }
}

function tryProcessSingleWithHds(
  bundleName: string,
  rm: resourceManager.ResourceManager,
  rawPm: image.PixelMap,
  sizeVp: number,
  hasBorder: boolean
): image.PixelMap | null {
  let maskPm: image.PixelMap | null = null;
  try {
    const defDesc: DrawableDescriptor = rm.getDrawableDescriptorByName('layered_image', 0, 0);
    if (defDesc !== null && defDesc !== undefined && defDesc instanceof LayeredDrawableDescriptor) {
      const maskDesc: DrawableDescriptor = defDesc.getMask();
      maskPm = maskDesc.getPixelMap();
      return hdsDrawable.getHdsIcon(bundleName, rawPm, sizeVp, maskPm, hasBorder);
    }
  } catch (e) {
    const be = e as BusinessError;
    hilog.warn(0x0000, TAG, 'hdsDrawable.getHdsIcon err=%{public}d %{public}s',
      be.code ?? -1, be.message ?? '');
  } finally {
    safeReleasePixelMap(maskPm);
  }
  return null;
}

/**
 * 统一校验解析后图标位图的四角蒙版完整性：
 * - 四角全透明（clean_masked）：直接保留原蒙版，避免二次裁切或方框阴影；
 * - 未蒙版方形或上下角失配（如“上圆下方”）：优先调用 hdsDrawable.getHdsIcon 套用系统标准图标蒙版并复核；
 * - 若系统蒙版复核后仍不对称或不可用，则切回 usesSystemMask=false 由组件执行四角严格对称圆角裁切。
 */
function finalizeResolvedPixelMap(
  bundleName: string,
  rm: resourceManager.ResourceManager,
  candidatePm: image.PixelMap,
  sizeVp: number,
  hasBorder: boolean,
  defaultUsesSystemMask: boolean,
  allowHdsReMask: boolean
): FinalizedIconPixelMap {
  const sample: IconCornerAlphaSample | null = sampleIconCornerAlpha(candidatePm);
  if (sample === null) {
    return {
      pixelMap: candidatePm,
      usesSystemMask: defaultUsesSystemMask,
      reMasked: false,
      verdict: 'unknown'
    };
  }
  const verdict: IconCornerMaskVerdict = classifyIconCornerMask(sample);
  if (verdict === 'clean_masked') {
    return {
      pixelMap: candidatePm,
      usesSystemMask: true,
      reMasked: false,
      verdict: verdict
    };
  }
  if ((verdict === 'unmasked_square' || verdict === 'asymmetric_corners') && allowHdsReMask) {
    const reMaskedPm: image.PixelMap | null = tryProcessSingleWithHds(bundleName, rm, candidatePm, sizeVp, hasBorder);
    if (reMaskedPm !== null) {
      const reSample: IconCornerAlphaSample | null = sampleIconCornerAlpha(reMaskedPm);
      const reVerdict: IconCornerMaskVerdict | 'unknown' =
        reSample !== null ? classifyIconCornerMask(reSample) : 'unknown';
      if (reVerdict === 'clean_masked' || reVerdict === 'unknown') {
        safeReleasePixelMap(candidatePm);
        return {
          pixelMap: reMaskedPm,
          usesSystemMask: true,
          reMasked: true,
          verdict: reVerdict
        };
      }
      safeReleasePixelMap(reMaskedPm);
    }
  }
  hilog.info(
    0x0000,
    TAG,
    'icon corner fallback verdict=%{public}s corners=%{public}d,%{public}d,%{public}d,%{public}d',
    verdict,
    sample.topLeftAlpha,
    sample.topRightAlpha,
    sample.bottomLeftAlpha,
    sample.bottomRightAlpha
  );
  return {
    pixelMap: candidatePm,
    usesSystemMask: false,
    reMasked: false,
    verdict: verdict
  };
}

function resolveSelfAppIconId(): number {
  try {
    const bi: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
    );
    if (bi.appInfo !== undefined && bi.appInfo.iconId > 0) {
      return bi.appInfo.iconId;
    }
  } catch (_e) {
  }
  try {
    return $r('app.media.layered_image').id;
  } catch (_re) {
    return 0;
  }
}

/**
 * 同步解析指定模式与图标名对应的展示位图（支持系统主题覆盖、API 26 备用分层图标、四角蒙版完整性校验与零异常分层兜底）。
 */
export function resolveLaunchSplashIconSync(
  ctx: common.Context | null,
  modeRaw: string,
  savedAppIcon: string,
  targetSizeVp: number = 112,
  isPreview: boolean = false,
  isDarkSurface: boolean = false
): PreparedLaunchSplashIcon | null {
  const mode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(modeRaw);
  const plan: LaunchIconSourcePlan = resolveLaunchIconSourcePlan(mode, savedAppIcon);
  if (plan.kind === 'none') {
    return null;
  }

  // 「经典默认」模式：直接走本地分层双层资源，不受系统第三方主题或备用图标干扰
  if (plan.kind === 'default') {
    return {
      pixelMap: null,
      usesSystemMask: false,
      fallbackStyleId: plan.styleId,
      fallbackBgId: plan.bgId,
      isLightBg: plan.isLightBg,
      iconName: '',
      sourceKind: 'default_layers',
      isPreview: isPreview
    };
  }

  const sizeVp: number = Math.max(64, Math.min(144, Math.round(targetSizeVp)));
  const useHdsBorder: boolean = shouldUseHdsBorderForLaunchIcon(plan.isLightBg, isDarkSurface);
  const effectiveBundleName: string = resolveEffectiveBundleName(ctx);
  if (ctx !== null && ctx.resourceManager !== undefined) {
    const rm: resourceManager.ResourceManager = ctx.resourceManager;

    // 1. 跟随默认位（可能被系统主题 / 桌面第三方图标包 / DIY 自定义图标替换为其他图标）
    if (plan.kind === 'system_or_default') {
      const appIconId: number = resolveSelfAppIconId();
      if (appIconId > 0) {
        try {
          // type = 1：优先读取系统主题资源包中的当前应用图标
          const themeDesc: DrawableDescriptor = rm.getDrawableDescriptor(appIconId, 0, 1);
          if (themeDesc !== null && themeDesc !== undefined) {
            if (themeDesc instanceof LayeredDrawableDescriptor) {
              const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(effectiveBundleName, themeDesc, sizeVp, false);
              if (hdsPm !== null) {
                const fin: FinalizedIconPixelMap = finalizeResolvedPixelMap(effectiveBundleName, rm, hdsPm, sizeVp, false, true, true);
                return {
                  pixelMap: fin.pixelMap,
                  usesSystemMask: fin.usesSystemMask,
                  fallbackStyleId: plan.styleId,
                  fallbackBgId: plan.bgId,
                  isLightBg: plan.isLightBg,
                  iconName: '',
                  sourceKind: fin.reMasked ? 'theme_hds_single' : 'theme_hds_layered',
                  isPreview: isPreview
                };
              }
            }
            const rawPm: image.PixelMap = themeDesc.getPixelMap();
            if (rawPm !== null && rawPm !== undefined) {
              const finRaw: FinalizedIconPixelMap = finalizeResolvedPixelMap(effectiveBundleName, rm, rawPm, sizeVp, false, false, true);
              return {
                pixelMap: finRaw.pixelMap,
                usesSystemMask: finRaw.usesSystemMask,
                fallbackStyleId: plan.styleId,
                fallbackBgId: plan.bgId,
                isLightBg: plan.isLightBg,
                iconName: '',
                sourceKind: finRaw.reMasked ? 'theme_hds_single' : 'theme_drawable_raw',
                isPreview: isPreview
              };
            }
          }
        } catch (te) {
          const be = te as BusinessError;
          hilog.warn(0x0000, TAG, 'theme type=1 icon fallback err=%{public}d %{public}s',
            be.code ?? -1, be.message ?? '');
        }
      }
      // 主题读取不可用时回退本应用默认分层图标 + HDS 超椭圆遮罩
      try {
        const defDesc: DrawableDescriptor = rm.getDrawableDescriptorByName('layered_image', 0, 0);
        if (defDesc !== null && defDesc !== undefined && defDesc instanceof LayeredDrawableDescriptor) {
          const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(effectiveBundleName, defDesc, sizeVp, false);
          if (hdsPm !== null) {
            const finDef: FinalizedIconPixelMap = finalizeResolvedPixelMap(effectiveBundleName, rm, hdsPm, sizeVp, false, true, false);
            return {
              pixelMap: finDef.pixelMap,
              usesSystemMask: finDef.usesSystemMask,
              fallbackStyleId: plan.styleId,
              fallbackBgId: plan.bgId,
              isLightBg: plan.isLightBg,
              iconName: '',
              sourceKind: 'theme_hds_layered',
              isPreview: isPreview
            };
          }
        }
      } catch (_de) {
      }
    }

    // 2. 应用内 API 26 备用分层图标（60 款自定义桌面图标；浅色表面白底图标启用 HDS 原生超椭圆细描边）
    if (plan.kind === 'alternate' && plan.layeredResName !== '') {
      try {
        const altDesc: DrawableDescriptor = rm.getDrawableDescriptorByName(plan.layeredResName, 0, 0);
        if (altDesc !== null && altDesc !== undefined) {
          if (altDesc instanceof LayeredDrawableDescriptor) {
            const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(effectiveBundleName, altDesc, sizeVp, useHdsBorder);
            if (hdsPm !== null) {
              const finAlt: FinalizedIconPixelMap = finalizeResolvedPixelMap(
                effectiveBundleName,
                rm,
                hdsPm,
                sizeVp,
                useHdsBorder,
                true,
                true
              );
              return {
                pixelMap: finAlt.pixelMap,
                usesSystemMask: finAlt.usesSystemMask,
                fallbackStyleId: plan.styleId,
                fallbackBgId: plan.bgId,
                isLightBg: plan.isLightBg,
                iconName: plan.iconName,
                sourceKind: 'alternate_hds_layered',
                isPreview: isPreview
              };
            }
          }
          const rawAltPm: image.PixelMap = altDesc.getPixelMap();
          if (rawAltPm !== null && rawAltPm !== undefined) {
            const finAltRaw: FinalizedIconPixelMap = finalizeResolvedPixelMap(
              effectiveBundleName,
              rm,
              rawAltPm,
              sizeVp,
              useHdsBorder,
              false,
              true
            );
            return {
              pixelMap: finAltRaw.pixelMap,
              usesSystemMask: finAltRaw.usesSystemMask,
              fallbackStyleId: plan.styleId,
              fallbackBgId: plan.bgId,
              isLightBg: plan.isLightBg,
              iconName: plan.iconName,
              sourceKind: finAltRaw.reMasked ? 'alternate_hds_layered' : 'alternate_drawable_raw',
              isPreview: isPreview
            };
          }
        }
      } catch (ae) {
        const be = ae as BusinessError;
        hilog.warn(0x0000, TAG, 'alternate icon decode fallback res=%{public}s err=%{public}d',
          plan.layeredResName, be.code ?? -1);
      }
    }
  }

  return {
    pixelMap: null,
    usesSystemMask: false,
    fallbackStyleId: plan.styleId,
    fallbackBgId: plan.bgId,
    isLightBg: plan.isLightBg,
    iconName: plan.iconName,
    sourceKind: 'fallback_layers',
    isPreview: isPreview
  };
}

/**
 * 在 EntryAbility.setupWindowAndLoad 调用 loadContent 之前预备一次性冷启动图标，
 * 确保 Index 首帧同步渲染零闪跳。
 */
export function armColdLaunchSplash(
  ctx: common.Context | null,
  cfg: AppSettings,
  privacyAccepted: boolean,
  hasIncomingLink: boolean,
  isDarkSurface: boolean = false
): boolean {
  const allow: boolean = shouldShowColdLaunchSplash({
    mode: cfg.launchSplashIconMode,
    alreadyConsumed: coldLaunchConsumed,
    privacyAccepted: privacyAccepted,
    hasIncomingLink: hasIncomingLink
  });
  if (!allow) {
    releaseLaunchSplashIcon(pendingColdLaunchIcon);
    pendingColdLaunchIcon = null;
    if (hasIncomingLink) {
      coldLaunchConsumed = true;
    }
    return false;
  }
  releaseLaunchSplashIcon(pendingColdLaunchIcon);
  pendingColdLaunchIcon = resolveLaunchSplashIconSync(
    ctx,
    cfg.launchSplashIconMode,
    cfg.appIcon,
    112,
    false,
    isDarkSurface
  );
  if (pendingColdLaunchIcon !== null) {
    hilog.info(
      0x0000,
      TAG,
      'cold launch icon armed mode=%{public}s icon=%{public}s src=%{public}s mask=%{public}s dark=%{public}s',
      cfg.launchSplashIconMode,
      pendingColdLaunchIcon.iconName,
      pendingColdLaunchIcon.sourceKind,
      String(pendingColdLaunchIcon.usesSystemMask),
      String(isDarkSurface)
    );
  }
  return pendingColdLaunchIcon !== null;
}

/** 一次性消费冷启动图标快照；消费后锁死进程标志，防止热启动/返回前台/旋转重复触发 */
export function consumeColdLaunchSplash(): PreparedLaunchSplashIcon | null {
  if (coldLaunchConsumed) {
    releaseLaunchSplashIcon(pendingColdLaunchIcon);
    pendingColdLaunchIcon = null;
    return null;
  }
  coldLaunchConsumed = true;
  const out: PreparedLaunchSplashIcon | null = pendingColdLaunchIcon;
  pendingColdLaunchIcon = null;
  return out;
}

/** 释放尚未被消费的冷启动缓存（用于 EntryAbility.onDestroy 兜底） */
export function disposePendingColdLaunchSplash(): void {
  releaseLaunchSplashIcon(pendingColdLaunchIcon);
  pendingColdLaunchIcon = null;
}

/**
 * 静默与系统 BMS 对齐当前生效的 API 26 备用图标状态：
 * 当系统因切换主题/恢复默认/应用分身停用备用图标时，自动修正本地 cfg.appIcon，避免后续冷启动图标与桌面脱节。
 */
export function reconcileAlternateIconStateAsync(): void {
  try {
    bundleManager.getAlternateIcons().then((list: Array<bundleManager.AlternateIconInfo>) => {
      let active: string = '';
      for (let i = 0; i < list.length; i++) {
        if (list[i].enabled) {
          active = list[i].iconName;
          break;
        }
      }
      const cfg: AppSettings = PrefsStore.settings();
      if (cfg.appIcon !== active) {
        cfg.appIcon = active;
        PrefsStore.saveSettings(cfg);
        hilog.info(0x0000, TAG, 'reconciled appIcon with BMS -> %{public}s', active);
      }
    }).catch((err: BusinessError) => {
      if (err.code === 17700311) {
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.appIcon !== '') {
          cfg.appIcon = '';
          PrefsStore.saveSettings(cfg);
        }
      }
    });
  } catch (_e) {
  }
}
