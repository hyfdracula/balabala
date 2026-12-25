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
import { hilog } from '@kit.PerformanceAnalysisKit';
import { hdsDrawable } from '@kit.UIDesignKit';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import {
  LaunchIconSourcePlan,
  LaunchSplashIconMode,
  normalizeLaunchSplashIconMode,
  resolveLaunchIconSourcePlan,
  shouldShowColdLaunchSplash
} from './LaunchSplashPolicy';

const TAG: string = 'LaunchIconRes';
const APP_BUNDLE_NAME: string = 'com.balabala.app';

export type ResolvedLaunchIconSourceKind =
  | 'theme_hds_layered'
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

function tryProcessLayeredWithHds(
  desc: LayeredDrawableDescriptor,
  sizeVp: number
): image.PixelMap | null {
  try {
    return hdsDrawable.getHdsLayeredIcon(APP_BUNDLE_NAME, desc, sizeVp, false);
  } catch (e) {
    const be = e as BusinessError;
    hilog.warn(0x0000, TAG, 'hdsDrawable.getHdsLayeredIcon err=%{public}d %{public}s',
      be.code ?? -1, be.message ?? '');
    return null;
  }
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
 * 同步解析指定模式与图标名对应的展示位图（支持系统主题覆盖、API 26 备用分层图标与零异常分层兜底）。
 */
export function resolveLaunchSplashIconSync(
  ctx: common.Context | null,
  modeRaw: string,
  savedAppIcon: string,
  targetSizeVp: number = 112,
  isPreview: boolean = false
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
  if (ctx !== null && ctx.resourceManager !== undefined) {
    const rm = ctx.resourceManager;

    // 1. 跟随默认位（可能被系统主题 / 桌面第三方图标包替换为其他图标，如哔哩哔哩图标）
    if (plan.kind === 'system_or_default') {
      const appIconId: number = resolveSelfAppIconId();
      if (appIconId > 0) {
        try {
          // type = 1：优先读取系统主题资源包中的当前应用图标
          const themeDesc: DrawableDescriptor = rm.getDrawableDescriptor(appIconId, 0, 1);
          if (themeDesc instanceof LayeredDrawableDescriptor) {
            const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(themeDesc, sizeVp);
            if (hdsPm !== null) {
              return {
                pixelMap: hdsPm,
                usesSystemMask: true,
                fallbackStyleId: plan.styleId,
                fallbackBgId: plan.bgId,
                isLightBg: plan.isLightBg,
                iconName: '',
                sourceKind: 'theme_hds_layered',
                isPreview: isPreview
              };
            }
          }
          const rawPm: image.PixelMap = themeDesc.getPixelMap();
          return {
            pixelMap: rawPm,
            usesSystemMask: false,
            fallbackStyleId: plan.styleId,
            fallbackBgId: plan.bgId,
            isLightBg: plan.isLightBg,
            iconName: '',
            sourceKind: 'theme_drawable_raw',
            isPreview: isPreview
          };
        } catch (te) {
          const be = te as BusinessError;
          hilog.warn(0x0000, TAG, 'theme type=1 icon fallback err=%{public}d %{public}s',
            be.code ?? -1, be.message ?? '');
        }
      }
      // 主题读取不可用时回退本应用默认分层图标 + HDS 超椭圆遮罩
      try {
        const defDesc: DrawableDescriptor = rm.getDrawableDescriptorByName('layered_image', 0, 0);
        if (defDesc instanceof LayeredDrawableDescriptor) {
          const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(defDesc, sizeVp);
          if (hdsPm !== null) {
            return {
              pixelMap: hdsPm,
              usesSystemMask: true,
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

    // 2. 应用内 API 26 备用分层图标（60 款自定义桌面图标）
    if (plan.kind === 'alternate' && plan.layeredResName !== '') {
      try {
        const altDesc: DrawableDescriptor = rm.getDrawableDescriptorByName(plan.layeredResName, 0, 0);
        if (altDesc instanceof LayeredDrawableDescriptor) {
          const hdsPm: image.PixelMap | null = tryProcessLayeredWithHds(altDesc, sizeVp);
          if (hdsPm !== null) {
            return {
              pixelMap: hdsPm,
              usesSystemMask: true,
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
        return {
          pixelMap: rawAltPm,
          usesSystemMask: false,
          fallbackStyleId: plan.styleId,
          fallbackBgId: plan.bgId,
          isLightBg: plan.isLightBg,
          iconName: plan.iconName,
          sourceKind: 'alternate_drawable_raw',
          isPreview: isPreview
        };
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
  hasIncomingLink: boolean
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
  pendingColdLaunchIcon = resolveLaunchSplashIconSync(ctx, cfg.launchSplashIconMode, cfg.appIcon, 112, false);
  if (pendingColdLaunchIcon !== null) {
    hilog.info(
      0x0000,
      TAG,
      'cold launch icon armed mode=%{public}s icon=%{public}s src=%{public}s mask=%{public}s',
      cfg.launchSplashIconMode,
      pendingColdLaunchIcon.iconName,
      pendingColdLaunchIcon.sourceKind,
      String(pendingColdLaunchIcon.usesSystemMask)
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
