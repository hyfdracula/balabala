/**
 * 实时桌面图标渲染组件与冷启动自适应图标过渡层：
 * - ActiveAppIconView：优先渲染与桌面一致的 HDS/主题 PixelMap，无位图时同步回退 AppIconCatalog 原生分层叠加；
 * - LaunchIconSplashOverlay：承接系统纯净同色冷启动窗口，首帧居中展示与桌面一致的图标并柔和融出，绝不阻塞首页加载。
 */
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppIconCatalog } from './AppIconCatalog';
import { PreparedLaunchSplashIcon } from './LaunchIconResolver';
import {
  computeLaunchSplashGeometry,
  computeLaunchSplashTiming,
  LaunchSplashGeometry,
  LaunchSplashTiming,
  resolveLaunchSplashBgHex
} from './LaunchSplashPolicy';
import { ANIM_SPEED_BALANCED, MOTION_VIVID } from './Motion';
import { StorageKeys } from './StorageKeys';

/** 统一应用图标展示组件（用于启动过渡层、隐私门控弹窗等场景；PixelMap 以普通字段传递避免 @Prop 深拷贝破坏原生句柄） */
@Component
export struct ActiveAppIconView {
  pixelMap: image.PixelMap | null = null;
  @Prop usesSystemMask: boolean = false;
  @Prop fallbackStyleId: string = 'play_tv';
  @Prop fallbackBgId: string = 'pink';
  @Prop isLightBg: boolean = false;
  @Prop sizeVp: number = 96;
  @Prop radiusVp: number = 22;
  @Prop isDarkSurface: boolean = false;

  build() {
    if (this.pixelMap !== null) {
      if (this.usesSystemMask) {
        // 已携带系统/主题透明蒙版的 PixelMap 严禁挂载无圆角组件阴影，防止 Rosen 绘制方底矩形阴影造成“上圆下方”伪影；
        // 浅色白底图标轮廓由 HDS 原生超椭圆细描边（hasBorder）负责。
        Image(this.pixelMap)
          .width(this.sizeVp)
          .height(this.sizeVp)
          .objectFit(ImageFit.Contain)
          .syncLoad(true)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Image(this.pixelMap)
            .width(this.sizeVp)
            .height(this.sizeVp)
            .objectFit(ImageFit.Cover)
            .syncLoad(true)
        }
        .width(this.sizeVp)
        .height(this.sizeVp)
        .borderRadius(this.radiusVp)
        .clip(true)
        .border({
          width: this.isLightBg ? 0.8 : 0.5,
          color: this.isLightBg
            ? (this.isDarkSurface ? '#33FFFFFF' : '#240F172A')
            : (this.isDarkSurface ? '#24FFFFFF' : '#140F172A')
        })
      }
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Image(AppIconCatalog.visualOf(this.fallbackStyleId, this.fallbackBgId).bgRes)
          .width(this.sizeVp)
          .height(this.sizeVp)
          .objectFit(ImageFit.Cover)
          .syncLoad(true)
        Image(AppIconCatalog.visualOf(this.fallbackStyleId, this.fallbackBgId).fgRes)
          .width(this.sizeVp)
          .height(this.sizeVp)
          .objectFit(ImageFit.Contain)
          .syncLoad(true)
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.radiusVp)
      .clip(true)
      .border({
        width: this.isLightBg ? 0.8 : 0.5,
        color: this.isLightBg
          ? (this.isDarkSurface ? '#33FFFFFF' : '#240F172A')
          : (this.isDarkSurface ? '#24FFFFFF' : '#140F172A')
      })
    }
  }
}

/** 冷启动/设置预览全屏图标过渡覆盖层 */
@Component
export struct LaunchIconSplashOverlay {
  splashIcon: PreparedLaunchSplashIcon | null = null;
  @Prop @Watch('onForceDismissTick') forceDismissTick: number = 0;
  onFinished: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.MOTION_MODE) motionMode: string = MOTION_VIVID;
  @StorageProp(StorageKeys.ANIMATION_SPEED) animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageProp('reduceMotion') reduceMotion: boolean = false;

  @State private overlayOpacity: number = 1;
  @State private iconScale: number = 1;
  @State private fading: boolean = false;

  private holdTimer: number = -1;
  private fadeTimer: number = -1;
  private watchdogTimer: number = -1;
  private finishedOnce: boolean = false;
  private holdScheduled: boolean = false;
  private activeTiming: LaunchSplashTiming | null = null;

  aboutToAppear(): void {
    const isPreview: boolean = this.splashIcon !== null && this.splashIcon.isPreview;
    const timing: LaunchSplashTiming = computeLaunchSplashTiming(
      this.motionMode,
      this.animationSpeed,
      this.reduceMotion,
      isPreview
    );
    this.activeTiming = timing;
    // 仅在 aboutToAppear 启动硬看门狗，真正的驻留倒计时延后至首帧 onAreaChange 落位上屏后再开启，
    // 彻底杜绝冷启动首帧构建耗时吃掉 holdMs 导致用户看不到自定义启动图标的竞态
    this.watchdogTimer = setTimeout(() => {
      this.watchdogTimer = -1;
      this.finishNow();
    }, timing.hardTimeoutMs);
  }

  private scheduleHoldAfterFirstLayout(): void {
    if (this.holdScheduled || this.finishedOnce) {
      return;
    }
    this.holdScheduled = true;
    const timing: LaunchSplashTiming = this.activeTiming ?? computeLaunchSplashTiming(
      this.motionMode,
      this.animationSpeed,
      this.reduceMotion,
      this.splashIcon !== null && this.splashIcon.isPreview
    );
    hilog.info(
      0x0000,
      'LaunchIconRes',
      'splash first-frame laid out holdMs=%{public}d fadeMs=%{public}d preview=%{public}s',
      timing.holdMs,
      timing.fadeMs,
      String(this.splashIcon !== null && this.splashIcon.isPreview)
    );
    this.holdTimer = setTimeout(() => {
      this.holdTimer = -1;
      this.startFadeOut(timing);
    }, timing.holdMs);
  }

  aboutToDisappear(): void {
    this.clearTimers();
  }

  private onForceDismissTick(): void {
    if (this.forceDismissTick > 0) {
      this.finishNow();
    }
  }

  private clearTimers(): void {
    if (this.holdTimer >= 0) {
      clearTimeout(this.holdTimer);
      this.holdTimer = -1;
    }
    if (this.fadeTimer >= 0) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
    if (this.watchdogTimer >= 0) {
      clearTimeout(this.watchdogTimer);
      this.watchdogTimer = -1;
    }
  }

  private startFadeOut(timing: LaunchSplashTiming): void {
    if (this.fading || this.finishedOnce) {
      return;
    }
    this.fading = true;
    try {
      this.getUIContext().animateTo({
        duration: timing.fadeMs,
        curve: Curve.EaseOut
      }, () => {
        this.overlayOpacity = 0;
        this.iconScale = timing.exitScale;
      });
    } catch (_e) {
      this.overlayOpacity = 0;
    }
    this.fadeTimer = setTimeout(() => {
      this.fadeTimer = -1;
      this.finishNow();
    }, timing.fadeMs + 24);
  }

  private finishNow(): void {
    if (this.finishedOnce) {
      return;
    }
    this.finishedOnce = true;
    this.clearTimers();
    this.onFinished();
  }

  private currentGeometry(): LaunchSplashGeometry {
    return computeLaunchSplashGeometry(this.winWidthVp, this.winHeightVp);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.splashIcon !== null) {
        ActiveAppIconView({
          pixelMap: this.splashIcon.pixelMap,
          usesSystemMask: this.splashIcon.usesSystemMask,
          fallbackStyleId: this.splashIcon.fallbackStyleId,
          fallbackBgId: this.splashIcon.fallbackBgId,
          isLightBg: this.splashIcon.isLightBg,
          sizeVp: this.currentGeometry().iconSizeVp,
          radiusVp: this.currentGeometry().radiusVp,
          isDarkSurface: this.themeDark
        })
          .id('launch_icon_splash_badge')
          .scale({ x: this.iconScale, y: this.iconScale })
      }
    }
    .id('launch_icon_splash_overlay')
    .width('100%')
    .height('100%')
    .backgroundColor(resolveLaunchSplashBgHex(this.themeDark, this.pureBlackDark))
    .opacity(this.overlayOpacity)
    .hitTestBehavior(HitTestMode.None)
    .expandSafeArea(
      [SafeAreaType.SYSTEM, SafeAreaType.CUTOUT],
      [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END]
    )
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (w > 0 && h > 0) {
        this.scheduleHoldAfterFirstLayout();
      }
    })
  }
}
