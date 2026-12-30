import { UIContext } from '@kit.ArkUI';
import { Motion } from '../../common/Motion';
import {
  SponsorSkipFadeGuardInput,
  SponsorSkipFadePhase,
  SponsorSkipFadeStateMachine,
  resolveSponsorSkipFadeTiming,
  shouldUseSponsorSkipFade
} from './SponsorSkipFadeRules';

/**
 * 空降片段跳过淡出淡入局部响应模型（`@Observed` + `@ObjectLink`）：
 * - 将过渡期间黑幕的挂载与不透明度动画从 `PlayerPage` / `StoryPage` / `InAppPip` 宿主整树物理隔离；
 * - 常规播放期 `visible === false`，舞台零额外节点与零重绘开销。
 */
@Observed
export class SponsorSkipFadeModel {
  visible: boolean = false;
  opacity: number = 0;
}

/**
 * 跨播放页、Story 竖屏连刷与应用内小窗共用的空降淡出淡入过渡控制器：
 * - 包装 `SponsorSkipFadeStateMachine` 并驱动 `UIContext.animateTo` 高帧率透明度插值；
 * - 在不满足动画条件（用户关闭开关 / 减弱动效 / 后台 / 纯听音频 / 旋转 / 一镜到底 / 跨度过短）时直通瞬时跳转。
 */
export class SponsorSkipFadeHost {
  readonly model: SponsorSkipFadeModel;
  private readonly getUiContext: () => UIContext | null;
  private readonly onExecuteSeek: (targetMs: number) => void;
  private readonly sm: SponsorSkipFadeStateMachine;

  constructor(
    model: SponsorSkipFadeModel,
    getUiContext: () => UIContext | null,
    onExecuteSeek: (targetMs: number) => void
  ) {
    this.model = model;
    this.getUiContext = getUiContext;
    this.onExecuteSeek = onExecuteSeek;
    this.sm = new SponsorSkipFadeStateMachine({
      onVisualState: (
        visible: boolean,
        targetOpacity: number,
        durationMs: number,
        phase: SponsorSkipFadePhase
      ) => {
        this.applyVisualState(visible, targetOpacity, durationMs, phase);
      },
      onExecuteSeek: (targetMs: number) => {
        this.onExecuteSeek(targetMs);
      }
    });
  }

  private applyVisualState(
    visible: boolean,
    targetOpacity: number,
    durationMs: number,
    phase: SponsorSkipFadePhase
  ): void {
    if (!visible) {
      this.model.opacity = 0;
      this.model.visible = false;
      return;
    }
    if (durationMs <= 0) {
      this.model.opacity = targetOpacity;
      this.model.visible = true;
      return;
    }
    if (!this.model.visible) {
      this.model.visible = true;
    }
    const uiCtx: UIContext | null = this.getUiContext();
    if (uiCtx !== null) {
      try {
        uiCtx.animateTo({
          duration: durationMs,
          curve: phase === 'fading_out' ? Curve.EaseIn : Curve.EaseOut,
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, () => {
          this.model.opacity = targetOpacity;
        });
        return;
      } catch (_e) {
      }
    }
    this.model.opacity = targetOpacity;
  }

  /**
   * 入口仲裁：满足视觉过渡条件则启动「淡出 -> 跳转 -> 淡入」状态机并返回 true；
   * 否则清理残余过渡并直接执行跳转返回 false。
   */
  triggerOrSeekDirect(
    targetMs: number,
    guard: SponsorSkipFadeGuardInput,
    animationSpeed: string,
    compactStage: boolean = false
  ): boolean {
    if (shouldUseSponsorSkipFade(guard)) {
      this.sm.trigger(targetMs, resolveSponsorSkipFadeTiming(animationSpeed, compactStage));
      return true;
    }
    this.sm.cancel(false);
    this.onExecuteSeek(targetMs);
    return false;
  }

  notifySeekLanded(landedMs: number): void {
    this.sm.notifySeekLanded(landedMs);
  }

  notifyTimeProgress(currentMs: number): void {
    this.sm.notifyTimeProgress(currentMs);
  }

  isActive(): boolean {
    return this.sm.isActive();
  }

  cancel(flushPendingSeek: boolean): void {
    this.sm.cancel(flushPendingSeek);
  }

  dispose(): void {
    this.sm.dispose();
    this.model.opacity = 0;
    this.model.visible = false;
  }
}

/**
 * 视频舞台空降跳过淡出淡入黑幕叠加层：
 * - 置于 XComponent / ColorSurfaceView / VrSurfaceView 之上、弹幕与播控控件之下；
 * - 严格声明 `HitTestMode.None`，杜绝拦截单击、双击暂停与滑动手势（#648）。
 */
@Component
export struct SponsorSkipFadeOverlay {
  @ObjectLink model: SponsorSkipFadeModel;
  @Prop overlayId: string = 'player_sponsor_skip_fade_veil';

  build() {
    if (this.model.visible) {
      Row()
        .id(this.overlayId)
        .width('100%')
        .height('100%')
        .backgroundColor('#000000')
        .opacity(this.model.opacity)
        .hitTestBehavior(HitTestMode.None)
    }
  }
}
