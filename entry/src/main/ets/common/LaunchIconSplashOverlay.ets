/**
 * 实时桌面图标渲染组件与冷启动自适应图标 + 灵动封面汇聚过渡层：
 * - ActiveAppIconView：优先渲染与桌面一致的 HDS/主题 PixelMap，无位图时同步回退 AppIconCatalog 原生分层叠加；
 * - LaunchChoreoFloatingCover：固定落位尺寸（slot.w x slot.h）的零重排 GPU 合成封面节点，仅驱动 translate / scale / rotate / opacity；
 * - LaunchIconSplashOverlay：默认执行「品牌图标唤醒 -> 本地预缓存封面扇形跃出 -> 中心图标原地消散 + 1:1 磁吸落位首页单列/多列槽位」三段式转场，
 *   无本地缓存、非推荐落地页或关闭开关时自动无缝回退极简图标融出，全程 HitTestMode.None 绝不阻塞触控与首页加载。
 */
import { curves } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HOME_COVER_ASPECT_DEFAULT } from '../feature/home/HomeCoverAspectPolicy';
import {
  HOME_COVER_MARGIN_CUSTOM_DEFAULT,
  HOME_COVER_MARGIN_DEFAULT_VP,
  resolveHomeCoverMarginOverride
} from '../feature/home/HomeCoverMarginPolicy';
import { PLAYER_INFO_BOX_STYLE_DEFAULT } from '../feature/player/PlayerInfoBoxStylePolicy';
import { AppIconCatalog } from './AppIconCatalog';
import { LaunchChoreoBoundEntry, LaunchCoverChoreoCoordinator } from './LaunchCoverChoreoCoordinator';
import {
  computeLaunchCoverChoreoTiming,
  computeLaunchCoverFanPlan,
  LAUNCH_SPLASH_COVER_CHOREO_DEFAULT,
  LaunchCoverChoreoTiming,
  LaunchCoverFanPlan,
  LaunchCoverFanPose,
  LaunchCoverTargetSlot,
  shouldRunLaunchCoverChoreo
} from './LaunchCoverChoreoPolicy';
import { PreparedLaunchSplashIcon } from './LaunchIconResolver';
import {
  computeLaunchSplashGeometry,
  computeLaunchSplashTiming,
  LAUNCH_SPLASH_ICON_FOLLOW,
  LaunchSplashGeometry,
  LaunchSplashTiming,
  resolveLaunchSplashBgHex
} from './LaunchSplashPolicy';
import { ANIM_SPEED_BALANCED, MOTION_VIVID } from './Motion';
import { resolveFeedCoverSourceSize } from './ScrollPerfRules';
import { StorageKeys } from './StorageKeys';

const CHOREO_FAN_CURVE: ICurve = curves.cubicBezierCurve(0.22, 1.24, 0.36, 1.0);
const CHOREO_ICON_SHIFT_CURVE: ICurve = curves.cubicBezierCurve(0.22, 1.12, 0.36, 1.0);
const CHOREO_SNAP_CURVE: ICurve = curves.cubicBezierCurve(0.22, 1.0, 0.36, 1.0);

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

/** 单张预缓存封面纯 GPU 合成飞行节点（恒定目标宽高，零 Measure/Layout 重排，复用与 MorphVideoCard 一致的 sourceSize 共享解码缓存） */
@Component
struct LaunchChoreoFloatingCover {
  entry: LaunchChoreoBoundEntry = {
    id: '',
    itemIndex: 0,
    coverUri: '',
    slot: {
      itemIndex: 0,
      slotKind: 'grid',
      col: 0,
      row: 0,
      cols: 2,
      x: 0,
      y: 0,
      w: 160,
      h: 92,
      topRadius: 12,
      bottomRadius: 12
    }
  };
  pose: LaunchCoverFanPose = {
    slotIndex: 0,
    itemIndex: 0,
    fanCx: 195,
    fanCy: 300,
    fanScale: 0.65,
    fanAngleDeg: 0,
    staggerOrder: 0,
    fanRadiusVp: 11,
    showShadow: true,
    zOrder: 10
  };
  iconStartCx: number = 195;
  iconStartCy: number = 422;
  layoutMode: string = 'grid2';
  fanStaggerMs: number = 25;
  snapStaggerMs: number = 16;
  isDarkSurface: boolean = false;
  @Prop phase: number = 0;

  private slotCenterX(): number {
    return this.entry.slot.x + this.entry.slot.w * 0.5;
  }

  private slotCenterY(): number {
    return this.entry.slot.y + this.entry.slot.h * 0.5;
  }

  private curTx(): number {
    if (this.phase === 1) {
      return this.pose.fanCx - this.slotCenterX();
    }
    if (this.phase >= 2) {
      return 0;
    }
    return this.iconStartCx - this.slotCenterX();
  }

  private curTy(): number {
    if (this.phase === 1) {
      return this.pose.fanCy - this.slotCenterY();
    }
    if (this.phase >= 2) {
      return 0;
    }
    return this.iconStartCy - this.slotCenterY();
  }

  private curScale(): number {
    if (this.phase === 1) {
      return this.pose.fanScale;
    }
    if (this.phase >= 2) {
      return 1;
    }
    return 0.24;
  }

  private curAngle(): number {
    if (this.phase === 1) {
      return this.pose.fanAngleDeg;
    }
    if (this.phase >= 2) {
      return 0;
    }
    return this.pose.fanAngleDeg * 0.45;
  }

  private curOpacity(): number {
    return this.phase >= 1 ? 1 : 0;
  }

  private curRimOpacity(): number {
    return this.phase === 1 ? 1 : 0;
  }

  private curTopRadius(): number {
    return this.phase >= 2 ? this.entry.slot.topRadius : this.pose.fanRadiusVp;
  }

  private curBottomRadius(): number {
    return this.phase >= 2 ? this.entry.slot.bottomRadius : this.pose.fanRadiusVp;
  }

  private curAnim(): AnimateParam | null {
    if (this.phase === 1) {
      return {
        duration: 340,
        delay: this.pose.staggerOrder * this.fanStaggerMs,
        curve: CHOREO_FAN_CURVE
      };
    }
    if (this.phase >= 2) {
      return {
        duration: 380,
        delay: this.pose.staggerOrder * this.snapStaggerMs,
        curve: CHOREO_SNAP_CURVE
      };
    }
    return null;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.entry.coverUri)
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .autoResize(true)
        .sourceSize(resolveFeedCoverSourceSize(
          this.layoutMode,
          this.entry.slot.cols,
          this.layoutMode === 'large' || this.entry.slot.slotKind === 'hero',
          false
        ))
        .draggable(false)
        .syncLoad(true)

      Row()
        .width('100%')
        .height('100%')
        .borderRadius({
          topLeft: this.curTopRadius(),
          topRight: this.curTopRadius(),
          bottomLeft: this.curBottomRadius(),
          bottomRight: this.curBottomRadius()
        })
        .border({
          width: 1,
          color: this.isDarkSurface ? '#47FFFFFF' : (this.pose.showShadow ? '#80FFFFFF' : '#260F172A')
        })
        .opacity(this.curRimOpacity())
        .animation(this.curAnim())
        .hitTestBehavior(HitTestMode.None)
    }
    .id('launch_choreo_cover_' + String(this.pose.slotIndex))
    .position({ x: this.entry.slot.x, y: this.entry.slot.y })
    .width(this.entry.slot.w)
    .height(this.entry.slot.h)
    .borderRadius({
      topLeft: this.curTopRadius(),
      topRight: this.curTopRadius(),
      bottomLeft: this.curBottomRadius(),
      bottomRight: this.curBottomRadius()
    })
    .clip(true)
    .shadow((this.phase === 1 && this.pose.showShadow) ? {
      radius: 22,
      color: this.isDarkSurface ? '#54000000' : '#260F172A',
      offsetX: 0,
      offsetY: 8
    } : undefined)
    .zIndex(this.phase === 1 ? this.pose.zOrder : 1)
    .opacity(this.curOpacity())
    .scale({ x: this.curScale(), y: this.curScale(), centerX: '50%', centerY: '50%' })
    .rotate({ z: 1, angle: this.curAngle(), centerX: '50%', centerY: '50%' })
    .translate({ x: this.curTx(), y: this.curTy() })
    .animation(this.curAnim())
    .hitTestBehavior(HitTestMode.None)
  }
}

/** 冷启动/设置预览全屏图标与灵动封面汇聚覆盖层 */
@Component
export struct LaunchIconSplashOverlay {
  splashIcon: PreparedLaunchSplashIcon | null = null;
  @Prop @Watch('onForceDismissTick') forceDismissTick: number = 0;
  onFinished: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) @Watch('onViewportResizeDuringSplash') winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) @Watch('onViewportResizeDuringSplash') winHeightVp: number = 844;
  @StorageLink(StorageKeys.TOP_INSET) topInset: number = 38;
  @StorageLink(StorageKeys.SHELL_TAB) shellTab: number = 0;
  @StorageLink('homeActiveTab') homeActiveTab: string = 'rcmd';
  @StorageLink('homeLayout') homeLayout: string = 'grid2';
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_ASPECT_RATIO) homeCoverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_ENABLED) homeCoverMarginEnabled: boolean = HOME_COVER_MARGIN_CUSTOM_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_VP) homeCoverMarginVp: number = HOME_COVER_MARGIN_DEFAULT_VP;
  @StorageLink(StorageKeys.EFFECTIVE_FONT_SCALE) effectiveFontScale: number = 1.0;
  @StorageLink('immersiveCoverOn') immersiveCoverOn: boolean = false;
  @StorageLink(StorageKeys.LAUNCH_SPLASH_ICON_MODE) launchSplashIconMode: string = LAUNCH_SPLASH_ICON_FOLLOW;
  @StorageLink(StorageKeys.LAUNCH_SPLASH_COVER_CHOREO) launchSplashCoverChoreo: boolean = LAUNCH_SPLASH_COVER_CHOREO_DEFAULT;
  @StorageLink(StorageKeys.MOTION_MODE) motionMode: string = MOTION_VIVID;
  @StorageProp(StorageKeys.ANIMATION_SPEED) animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageProp('reduceMotion') reduceMotion: boolean = false;

  @State private overlayOpacity: number = 1;
  @State private backdropOpacity: number = 1;
  @State private iconOpacity: number = 1;
  @State private iconScale: number = 1;
  @State private iconOffsetY: number = 0;
  @State private glowOpacity: number = 0;
  @State private glowScale: number = 0.86;
  @State private glowOffsetY: number = 0;
  @State private choreoModeActive: boolean = false;
  @State private choreoPhase: number = 0;
  @State private choreoEntries: LaunchChoreoBoundEntry[] = [];
  @State private choreoGlowDiameter: number = 340;
  @State private fading: boolean = false;

  private choreoPlan: LaunchCoverFanPlan | null = null;
  private choreoTiming: LaunchCoverChoreoTiming | null = null;
  private lockedWinW: number = -1;
  private lockedWinH: number = -1;
  private holdTimer: number = -1;
  private fanTimer: number = -1;
  private snapTimer: number = -1;
  private previewFadeTimer: number = -1;
  private handoffTimer: number = -1;
  private fadeTimer: number = -1;
  private watchdogTimer: number = -1;
  private finishedOnce: boolean = false;
  private holdScheduled: boolean = false;
  private interruptedOnce: boolean = false;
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
    const cTiming: LaunchCoverChoreoTiming = computeLaunchCoverChoreoTiming(this.animationSpeed, isPreview);
    this.choreoTiming = cTiming;
    // 仅在 aboutToAppear 启动硬看门狗，真正的驻留倒计时延后至首帧 onAreaChange 落位上屏后再开启，
    // 彻底杜绝冷启动首帧构建耗时吃掉 holdMs 导致用户看不到自定义启动图标的竞态
    const maxWatchdogMs: number = Math.max(timing.hardTimeoutMs, cTiming.hardTimeoutMs);
    this.watchdogTimer = setTimeout(() => {
      this.watchdogTimer = -1;
      this.finishNow();
    }, maxWatchdogMs);
  }

  private onViewportResizeDuringSplash(): void {
    if (!this.choreoModeActive || this.finishedOnce) {
      return;
    }
    if (this.lockedWinW > 0 && this.lockedWinH > 0 &&
      (Math.abs(this.winWidthVp - this.lockedWinW) > 16 || Math.abs(this.winHeightVp - this.lockedWinH) > 16)) {
      this.handleUserInterrupt();
    }
  }

  private resolveCandidateEntries(isPreview: boolean): LaunchChoreoBoundEntry[] {
    if (isPreview) {
      return LaunchCoverChoreoCoordinator.buildPreviewEntries(
        this.winWidthVp,
        this.winHeightVp,
        this.topInset,
        this.homeLayout,
        this.playerInfoBoxStyle,
        this.homeCoverAspectRatio,
        this.effectiveFontScale,
        this.immersiveCoverOn,
        resolveHomeCoverMarginOverride(this.homeCoverMarginEnabled, this.homeCoverMarginVp)
      );
    }
    return LaunchCoverChoreoCoordinator.getColdStartEntries();
  }

  private scheduleHoldAfterFirstLayout(): void {
    if (this.holdScheduled || this.finishedOnce) {
      return;
    }
    this.holdScheduled = true;
    const isPreview: boolean = this.splashIcon !== null && this.splashIcon.isPreview;
    const candidateEntries: LaunchChoreoBoundEntry[] = this.resolveCandidateEntries(isPreview);
    const runChoreo: boolean = shouldRunLaunchCoverChoreo({
      coverChoreoEnabled: this.launchSplashCoverChoreo,
      iconMode: this.launchSplashIconMode,
      motionMode: this.motionMode,
      reduceMotion: this.reduceMotion,
      isPreview: isPreview,
      shellTab: this.shellTab,
      activeHomeTab: this.homeActiveTab,
      availableCoverCount: candidateEntries.length
    });

    if (runChoreo) {
      this.startCoverChoreography(candidateEntries, isPreview);
      return;
    }

    if (!isPreview) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
    }
    const timing: LaunchSplashTiming = this.activeTiming ?? computeLaunchSplashTiming(
      this.motionMode,
      this.animationSpeed,
      this.reduceMotion,
      isPreview
    );
    hilog.info(
      0x0000,
      'LaunchIconRes',
      'splash first-frame laid out holdMs=%{public}d fadeMs=%{public}d preview=%{public}s',
      timing.holdMs,
      timing.fadeMs,
      String(isPreview)
    );
    this.holdTimer = setTimeout(() => {
      this.holdTimer = -1;
      this.startFadeOut(timing);
    }, timing.holdMs);
  }

  private startCoverChoreography(entries: LaunchChoreoBoundEntry[], isPreview: boolean): void {
    const geom: LaunchSplashGeometry = this.currentGeometry();
    const slots: LaunchCoverTargetSlot[] = [];
    for (let i = 0; i < entries.length; i++) {
      slots.push(entries[i].slot);
    }
    const plan: LaunchCoverFanPlan = computeLaunchCoverFanPlan(
      slots,
      this.winWidthVp,
      this.winHeightVp,
      this.topInset,
      geom.iconSizeVp,
      this.homeLayout
    );
    const cTiming: LaunchCoverChoreoTiming = this.choreoTiming ??
      computeLaunchCoverChoreoTiming(this.animationSpeed, isPreview);

    this.lockedWinW = this.winWidthVp;
    this.lockedWinH = this.winHeightVp;
    this.choreoPlan = plan;
    this.choreoTiming = cTiming;
    this.choreoGlowDiameter = plan.glowDiameterVp;
    this.choreoEntries = entries;
    this.choreoPhase = 0;
    this.choreoModeActive = true;
    this.glowOpacity = 0.76;
    this.glowScale = 0.88;

    if (!isPreview) {
      LaunchCoverChoreoCoordinator.bindOverlayInterruptListener(() => {
        this.handleUserInterrupt();
      });
    }

    hilog.info(
      0x0000,
      'LaunchIconRes',
      'splash cover-choreo start covers=%{public}d layout=%{public}s preview=%{public}s',
      entries.length,
      this.homeLayout,
      String(isPreview)
    );

    // Stage 2 -> Stage 3 -> Stage 4 严格链式计时：彻底免疫冷启动首帧构建阻塞吃掉扇面展开时长
    const enterStage3Snap = (): void => {
      if (this.finishedOnce || this.interruptedOnce) {
        return;
      }
      this.choreoPhase = 2;
      hilog.info(0x0000, 'LaunchIconRes', 'splash cover-choreo phase=2 snap covers=%{public}d', entries.length);
      try {
        this.getUIContext().animateTo({
          duration: cTiming.iconDissolveMs,
          curve: Curve.EaseOut
        }, () => {
          this.iconScale = plan.iconExitScale;
          this.iconOpacity = 0;
        });
        this.getUIContext().animateTo({
          duration: cTiming.backdropFadeMs,
          curve: Curve.EaseOut
        }, () => {
          this.backdropOpacity = isPreview ? 0.88 : 0;
          this.glowOpacity = 0;
        });
      } catch (_e) {
        this.iconOpacity = 0;
        this.backdropOpacity = isPreview ? 0.88 : 0;
        this.glowOpacity = 0;
      }

      if (isPreview) {
        const previewOutWait: number = Math.max(220, cTiming.snapSettleMs - 100);
        this.previewFadeTimer = setTimeout(() => {
          this.previewFadeTimer = -1;
          if (this.finishedOnce) {
            return;
          }
          try {
            this.getUIContext().animateTo({
              duration: 190,
              curve: Curve.EaseOut
            }, () => {
              this.overlayOpacity = 0;
            });
          } catch (_e) {
            this.overlayOpacity = 0;
          }
        }, previewOutWait);
        this.fadeTimer = setTimeout(() => {
          this.fadeTimer = -1;
          this.finishNow();
        }, cTiming.snapSettleMs + 120);
      } else {
        this.handoffTimer = setTimeout(() => {
          this.handoffTimer = -1;
          if (this.finishedOnce || this.interruptedOnce) {
            return;
          }
          LaunchCoverChoreoCoordinator.revealUnderlyingCovers();
          try {
            this.getUIContext().animateTo({
              duration: 52,
              curve: Curve.Linear
            }, () => {
              this.overlayOpacity = 0;
            });
          } catch (_e) {
            this.overlayOpacity = 0;
          }
          this.fadeTimer = setTimeout(() => {
            this.fadeTimer = -1;
            this.finishNow();
          }, 68);
        }, cTiming.snapSettleMs);
      }
    };

    // Stage 2：品牌图标轻下沉微弹 + 本地预缓存封面错峰扇形跃出
    this.fanTimer = setTimeout(() => {
      this.fanTimer = -1;
      if (this.finishedOnce || this.interruptedOnce) {
        return;
      }
      this.choreoPhase = 1;
      hilog.info(0x0000, 'LaunchIconRes', 'splash cover-choreo phase=1 fan covers=%{public}d', entries.length);
      try {
        this.getUIContext().animateTo({
          duration: 320,
          curve: CHOREO_ICON_SHIFT_CURVE
        }, () => {
          this.iconOffsetY = plan.iconFanCy - plan.iconStartCy;
          this.iconScale = plan.iconFanScale;
          this.glowOffsetY = plan.glowCenterY - plan.iconStartCy;
          this.glowScale = 1.12;
          this.glowOpacity = 1;
        });
      } catch (_e) {
        this.iconOffsetY = plan.iconFanCy - plan.iconStartCy;
        this.iconScale = plan.iconFanScale;
      }
      this.snapTimer = setTimeout(() => {
        this.snapTimer = -1;
        enterStage3Snap();
      }, cTiming.stage2HoldMs);
    }, cTiming.stage1HoldMs);
  }

  private handleUserInterrupt(): void {
    if (this.finishedOnce || this.interruptedOnce) {
      return;
    }
    this.interruptedOnce = true;
    this.clearTimers();
    LaunchCoverChoreoCoordinator.revealUnderlyingCovers();
    try {
      this.getUIContext().animateTo({
        duration: 110,
        curve: Curve.EaseOut
      }, () => {
        this.overlayOpacity = 0;
      });
    } catch (_e) {
      this.overlayOpacity = 0;
    }
    this.fadeTimer = setTimeout(() => {
      this.fadeTimer = -1;
      this.finishNow();
    }, 120);
  }

  aboutToDisappear(): void {
    LaunchCoverChoreoCoordinator.bindOverlayInterruptListener(null);
    if (!(this.splashIcon !== null && this.splashIcon.isPreview)) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
    }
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
    if (this.fanTimer >= 0) {
      clearTimeout(this.fanTimer);
      this.fanTimer = -1;
    }
    if (this.snapTimer >= 0) {
      clearTimeout(this.snapTimer);
      this.snapTimer = -1;
    }
    if (this.previewFadeTimer >= 0) {
      clearTimeout(this.previewFadeTimer);
      this.previewFadeTimer = -1;
    }
    if (this.handoffTimer >= 0) {
      clearTimeout(this.handoffTimer);
      this.handoffTimer = -1;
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
    LaunchCoverChoreoCoordinator.bindOverlayInterruptListener(null);
    if (!(this.splashIcon !== null && this.splashIcon.isPreview)) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
    }
    this.clearTimers();
    this.onFinished();
  }

  private currentGeometry(): LaunchSplashGeometry {
    return computeLaunchSplashGeometry(this.winWidthVp, this.winHeightVp);
  }

  private poseOf(index: number): LaunchCoverFanPose {
    if (this.choreoPlan !== null && index >= 0 && index < this.choreoPlan.poses.length) {
      return this.choreoPlan.poses[index];
    }
    return {
      slotIndex: index,
      itemIndex: index,
      fanCx: this.winWidthVp * 0.5,
      fanCy: this.winHeightVp * 0.35,
      fanScale: 0.65,
      fanAngleDeg: 0,
      staggerOrder: index,
      fanRadiusVp: 11,
      showShadow: true,
      zOrder: 10
    };
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 1. 独立背景遮罩层（Stage 3 先于悬浮封面渐隐，露出底下首页顶底液态玻璃栏与卡片标题骨架）
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(resolveLaunchSplashBgHex(this.themeDark, this.pureBlackDark))
        .opacity(this.backdropOpacity)
        .expandSafeArea(
          [SafeAreaType.SYSTEM, SafeAreaType.CUTOUT],
          [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END]
        )
        .hitTestBehavior(HitTestMode.None)

      // 2. 零 FBO 高斯开销的柔和呼吸径向光晕（仅在封面汇聚开启时渲染）
      if (this.choreoModeActive) {
        Row()
          .width(this.choreoGlowDiameter)
          .height(this.choreoGlowDiameter)
          .borderRadius(this.choreoGlowDiameter * 0.5)
          .radialGradient({
            center: ['50%', '50%'],
            radius: '50%',
            colors: this.themeDark
              ? [['#42FB7299', 0.0], ['#1C8B5CF6', 0.46], ['#00FB7299', 1.0]]
              : [['#30FB7299', 0.0], ['#12FB7299', 0.50], ['#00FB7299', 1.0]]
          })
          .opacity(this.glowOpacity)
          .scale({ x: this.glowScale, y: this.glowScale })
          .translate({ y: this.glowOffsetY })
          .hitTestBehavior(HitTestMode.None)
      }

      // 3. 预缓存封面扇形跃出与 1:1 磁吸飞行层（左上原点全屏绝对定位层）
      if (this.choreoModeActive && this.choreoEntries.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          ForEach(this.choreoEntries, (entry: LaunchChoreoBoundEntry, idx: number) => {
            LaunchChoreoFloatingCover({
              entry: entry,
              pose: this.poseOf(idx),
              iconStartCx: this.choreoPlan !== null ? this.choreoPlan.iconStartCx : (this.winWidthVp * 0.5),
              iconStartCy: this.choreoPlan !== null ? this.choreoPlan.iconStartCy : (this.winHeightVp * 0.5),
              layoutMode: this.homeLayout,
              fanStaggerMs: this.choreoTiming !== null ? this.choreoTiming.fanStaggerMs : 25,
              snapStaggerMs: this.choreoTiming !== null ? this.choreoTiming.snapStaggerMs : 16,
              isDarkSurface: this.themeDark,
              phase: this.choreoPhase
            })
          }, (entry: LaunchChoreoBoundEntry) => entry.id)
        }
        .width('100%')
        .height('100%')
        .zIndex(2)
        .hitTestBehavior(HitTestMode.None)
      }

      // 4. 居中品牌图标层（Stage 2 轻下沉承托扇面，Stage 3 原地缩小柔和消散）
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
          .opacity(this.iconOpacity)
          .scale({ x: this.iconScale, y: this.iconScale })
          .translate({ y: this.iconOffsetY })
          .zIndex(3)
      }
    }
    .id('launch_icon_splash_overlay')
    .width('100%')
    .height('100%')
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
