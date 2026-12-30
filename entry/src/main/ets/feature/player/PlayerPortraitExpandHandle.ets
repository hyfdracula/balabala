import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette } from '../../common/Tokens';
import {
  PORTRAIT_EXPAND_HANDLE_HEIGHT_VP,
  PortraitExpandDragStepResult,
  PortraitExpandLevel,
  PortraitExpandLevelDragFinishResult,
  PortraitExpandStoryPullOutcome,
  PortraitStageExpandBounds,
  resolvePortraitBoundsMaxH,
  resolvePortraitExpandDragStep,
  resolvePortraitExpandLevelDragFinish,
  resolvePortraitExpandStoryOverPull
} from './PlayerPortraitExpandRules';

/**
 * 竖屏视频信息面板顶缘轻量化下拉拉手条（对标官方 B 站竖屏详情页顶边指示器）：
 * - 紧贴底部信息面板平直最顶沿（仅 16vp 高，零挤占简介/评论可视空间）；
 * - 支持上下跟手拖拽跨 16:9 / 半屏 / 左右顶边最大画幅平滑伸缩（基于 window 坐标差值避免位移反馈抖动），
 *   抵达最大画幅后继续下拉越过阈值松手可直接进入 Story 竖屏连刷，轻点可一键切换展开与默认 16:9 态；
 * - 箭头随拖拽进度在 0° <-> 180° 之间平滑旋转，浅色、深色及 OLED 纯黑模式下均清晰可辨。
 */
@Component
export struct PlayerPortraitExpandHandle {
  @Prop handleId: string = 'player_portrait_expand_handle';
  @Prop expanded: boolean = false;
  @Prop expandLevel: PortraitExpandLevel = 0;
  @Prop canPullToStory: boolean = false;
  @Prop dragging: boolean = false;
  @Prop compositing: boolean = false;
  @Prop expandProgress: number = 0;
  @Prop currentStageH: number = 220;
  @Prop bounds: PortraitStageExpandBounds = { eligible: false, normalH: 220, expandedH: 220, spanVp: 0, maxExpandedH: 220, maxSpanVp: 0 };

  onExpandDragStart: () => void = () => {};
  onExpandDragUpdate: (stageH: number) => void = () => {};
  onExpandDragEnd: (targetLevel: PortraitExpandLevel, changed: boolean, velocityY?: number) => void = () => {};
  onExpandDragCancel: () => void = () => {};
  onStoryPullUpdate: (hudText: string, armed: boolean) => void = () => {};
  onStoryPullEnd: (armed: boolean) => void = () => {};
  onStoryPullCancel: () => void = () => {};
  onToggle: () => void = () => {};
  resolveDragStartH?: () => number;

  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @State private pressed: boolean = false;
  @State private localDragging: boolean = false;
  @State private storyPullArmed: boolean = false;
  @State private storyPullShiftVp: number = 0;

  private dragStartH: number = 220;
  private dragStartGlobalY: number = Number.NaN;
  private dragStartOffsetY: number = 0;
  private lastTouchWindowY: number = Number.NaN;
  private dragStartLevel: PortraitExpandLevel = 0;
  private lastStageH: number = 220;
  private lastHitMin: boolean = false;
  private lastHitMax: boolean = false;
  private hadStoryOverPull: boolean = false;

  private extractGlobalY(e: GestureEvent): number {
    if (e.fingerList !== undefined && e.fingerList.length > 0) {
      const f: FingerInfo | undefined = e.fingerList[0];
      if (f !== undefined && Number.isFinite(f.globalY) && (f.globalX > 0 || f.globalY > 0)) {
        return f.globalY;
      }
    }
    if (Number.isFinite(this.lastTouchWindowY)) {
      return this.lastTouchWindowY;
    }
    return Number.NaN;
  }

  private resolvedStartLevel(): PortraitExpandLevel {
    if (this.expandLevel >= 2) {
      return 2;
    }
    if (this.expandLevel === 1 || this.expanded) {
      return 1;
    }
    return 0;
  }

  private isActiveVisual(): boolean {
    return this.pressed || this.localDragging || this.dragging || this.storyPullArmed;
  }

  private resetLocalDragState(): void {
    this.localDragging = false;
    this.pressed = false;
    this.storyPullArmed = false;
    this.storyPullShiftVp = 0;
    this.hadStoryOverPull = false;
    this.dragStartGlobalY = Number.NaN;
    this.dragStartOffsetY = 0;
  }

  private chevronAngle(): number {
    const p: number = (this.localDragging || this.dragging || this.compositing)
      ? Math.max(0, Math.min(1, this.expandProgress))
      : ((this.expandLevel > 0 || this.expanded) ? 1 : 0);
    return Math.round(p * 180);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(15)
        .maxFontScale(1.1)
        .fontColor([this.isActiveVisual() ? this.pal.accent : this.pal.dim2])
        .opacity(this.isActiveVisual() ? 0.95 : 0.72)
        .rotate({ angle: this.chevronAngle() })
        .translate({ y: this.storyPullShiftVp })
        .scale({
          x: this.storyPullArmed ? 1.18 : (this.isActiveVisual() ? 1.12 : 1.0),
          y: this.storyPullArmed ? 1.18 : (this.isActiveVisual() ? 1.12 : 1.0)
        })
        .animation((this.localDragging || this.dragging)
          ? null
          : { duration: Motion.scaleDuration(180, this.animationSpeed, 70), curve: Curve.EaseOut })
    }
    .id(this.handleId)
    .accessibilityText(this.expanded
      ? (this.canPullToStory ? '上滑恢复默认高度，继续下拉放大至满宽或进入竖屏观看' : '上滑或轻点恢复默认视频高度，继续下拉放大至满宽')
      : '下拉或轻点放大竖屏视频区域')
    .width('100%')
    .height(PORTRAIT_EXPAND_HANDLE_HEIGHT_VP)
    .padding({ top: 3, bottom: 0 })
    .onTouch((ev: TouchEvent) => {
      const t: TouchObject | undefined = (ev.touches !== undefined && ev.touches.length > 0)
        ? ev.touches[0]
        : ((ev.changedTouches !== undefined && ev.changedTouches.length > 0) ? ev.changedTouches[0] : undefined);
      if (t !== undefined && Number.isFinite(t.windowY)) {
        this.lastTouchWindowY = t.windowY;
      }
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.lastTouchWindowY = Number.NaN;
        if (!this.localDragging) {
          this.pressed = false;
        }
      }
    })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 3 })
          .onActionStart((e: GestureEvent) => {
            this.localDragging = true;
            this.pressed = true;
            this.storyPullArmed = false;
            this.storyPullShiftVp = 0;
            this.hadStoryOverPull = false;
            this.onExpandDragStart();
            const startH: number = this.resolveDragStartH !== undefined ? this.resolveDragStartH() : this.currentStageH;
            this.dragStartH = startH;
            this.lastStageH = startH;
            this.dragStartLevel = this.resolvedStartLevel();
            this.dragStartGlobalY = this.extractGlobalY(e);
            this.dragStartOffsetY = Number.isFinite(e.offsetY) ? e.offsetY : 0;
            const maxH: number = resolvePortraitBoundsMaxH(this.bounds);
            this.lastHitMin = startH <= this.bounds.normalH + 0.5;
            this.lastHitMax = startH >= maxH - 0.5;
          })
          .onActionUpdate((e: GestureEvent) => {
            const curGy: number = this.extractGlobalY(e);
            const dy: number = (Number.isFinite(this.dragStartGlobalY) && Number.isFinite(curGy))
              ? (curGy - this.dragStartGlobalY)
              : ((Number.isFinite(e.offsetY) ? e.offsetY : 0) - this.dragStartOffsetY);
            const step: PortraitExpandDragStepResult = resolvePortraitExpandDragStep(this.bounds, this.dragStartH, dy);
            const maxH: number = resolvePortraitBoundsMaxH(this.bounds);
            const rawH: number = step.rawStageH !== undefined ? step.rawStageH : step.stageH;
            const storyRes: PortraitExpandStoryPullOutcome = resolvePortraitExpandStoryOverPull(
              rawH,
              maxH,
              this.canPullToStory,
              this.hadStoryOverPull
            );
            if (storyRes.overPullVp > 4) {
              this.hadStoryOverPull = true;
            }
            const storyArmChanged: boolean = storyRes.armed !== this.storyPullArmed;
            this.storyPullArmed = storyRes.armed;
            this.storyPullShiftVp = storyRes.pullShiftVp;
            if (storyArmChanged || (step.hitMinBound && !this.lastHitMin) || (step.hitMaxBound && !this.lastHitMax)) {
              Haptics.tick();
            }
            this.lastHitMin = step.hitMinBound;
            this.lastHitMax = step.hitMaxBound;
            if (storyRes.shouldShowHud || this.hadStoryOverPull) {
              this.onStoryPullUpdate(storyRes.shouldShowHud ? storyRes.hudText : '', storyRes.armed);
            }
            if (Math.abs(step.stageH - this.lastStageH) >= 0.25 || ((step.hitMinBound || step.hitMaxBound) && step.stageH !== this.lastStageH)) {
              this.lastStageH = step.stageH;
              this.onExpandDragUpdate(step.stageH);
            }
          })
          .onActionEnd((e: GestureEvent) => {
            const armedStoryNow: boolean = this.storyPullArmed && this.canPullToStory;
            const velY: number = Number.isFinite(e.velocityY) ? e.velocityY : 0;
            const fin: PortraitExpandLevelDragFinishResult = resolvePortraitExpandLevelDragFinish(
              this.bounds,
              this.lastStageH,
              this.dragStartH,
              velY,
              this.dragStartLevel
            );
            this.resetLocalDragState();
            if (armedStoryNow) {
              this.onStoryPullEnd(true);
              return;
            }
            this.onStoryPullCancel();
            this.onExpandDragEnd(fin.targetLevel, fin.changed, velY);
          })
          .onActionCancel(() => {
            this.resetLocalDragState();
            this.onStoryPullCancel();
            this.onExpandDragCancel();
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.resetLocalDragState();
            this.onStoryPullCancel();
            Haptics.tick();
            this.onToggle();
          })
      )
    )
  }
}
