import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette } from '../../common/Tokens';
import {
  PORTRAIT_EXPAND_HANDLE_HEIGHT_VP,
  PortraitExpandDragFinishResult,
  PortraitExpandDragStepResult,
  PortraitStageExpandBounds,
  resolvePortraitExpandDragFinish,
  resolvePortraitExpandDragStep
} from './PlayerPortraitExpandRules';

/**
 * 竖屏视频信息面板顶缘轻量化下拉拉手条（对标官方 B 站竖屏详情页顶边指示器）：
 * - 紧贴底部信息面板平直最顶沿（仅 16vp 高，零挤占简介/评论可视空间）；
 * - 支持上下跟手拖拽实时放大/收回视频区域（基于 globalY 差值避免位移反馈抖动），轻点即可一键切换放大与默认 16:9 态；
 * - 箭头随拖拽进度在 0° <-> 180° 之间平滑旋转，浅色、深色及 OLED 纯黑模式下均清晰可辨。
 */
@Component
export struct PlayerPortraitExpandHandle {
  @Prop handleId: string = 'player_portrait_expand_handle';
  @Prop expanded: boolean = false;
  @Prop dragging: boolean = false;
  @Prop compositing: boolean = false;
  @Prop expandProgress: number = 0;
  @Prop currentStageH: number = 220;
  @Prop bounds: PortraitStageExpandBounds = { eligible: false, normalH: 220, expandedH: 220, spanVp: 0 };

  onExpandDragStart: () => void = () => {};
  onExpandDragUpdate: (stageH: number) => void = () => {};
  onExpandDragEnd: (targetExpanded: boolean, changed: boolean, velocityY?: number) => void = () => {};
  onExpandDragCancel: () => void = () => {};
  onToggle: () => void = () => {};
  resolveDragStartH?: () => number;

  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @State private pressed: boolean = false;
  @State private localDragging: boolean = false;

  private dragStartH: number = 220;
  private dragStartGlobalY: number = Number.NaN;
  private dragStartOffsetY: number = 0;
  private dragWasExpanded: boolean = false;
  private lastStageH: number = 220;
  private lastHitMin: boolean = false;
  private lastHitMax: boolean = false;

  private extractGlobalY(e: GestureEvent): number {
    if (e.fingerList !== undefined && e.fingerList.length > 0) {
      const f: FingerInfo | undefined = e.fingerList[0];
      if (f !== undefined && Number.isFinite(f.globalY) && (f.globalX > 0 || f.globalY > 0)) {
        return f.globalY;
      }
    }
    return Number.NaN;
  }

  private isActiveVisual(): boolean {
    return this.pressed || this.localDragging || this.dragging;
  }

  private chevronAngle(): number {
    const p: number = (this.localDragging || this.dragging || this.compositing)
      ? Math.max(0, Math.min(1, this.expandProgress))
      : (this.expanded ? 1 : 0);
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
        .scale({
          x: this.isActiveVisual() ? 1.12 : 1.0,
          y: this.isActiveVisual() ? 1.12 : 1.0
        })
        .animation((this.localDragging || this.dragging)
          ? null
          : { duration: Motion.scaleDuration(180, this.animationSpeed, 70), curve: Curve.EaseOut })
    }
    .id(this.handleId)
    .accessibilityText(this.expanded ? '上滑或轻点恢复默认视频高度' : '下拉或轻点放大竖屏视频区域')
    .width('100%')
    .height(PORTRAIT_EXPAND_HANDLE_HEIGHT_VP)
    .padding({ top: 3, bottom: 0 })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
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
            this.onExpandDragStart();
            const startH: number = this.resolveDragStartH !== undefined ? this.resolveDragStartH() : this.currentStageH;
            this.dragStartH = startH;
            this.lastStageH = startH;
            this.dragWasExpanded = this.expanded;
            this.dragStartGlobalY = this.extractGlobalY(e);
            this.dragStartOffsetY = Number.isFinite(e.offsetY) ? e.offsetY : 0;
            this.lastHitMin = startH <= this.bounds.normalH + 0.5;
            this.lastHitMax = startH >= this.bounds.expandedH - 0.5;
          })
          .onActionUpdate((e: GestureEvent) => {
            const curGy: number = this.extractGlobalY(e);
            const dy: number = (Number.isFinite(this.dragStartGlobalY) && Number.isFinite(curGy))
              ? (curGy - this.dragStartGlobalY)
              : ((Number.isFinite(e.offsetY) ? e.offsetY : 0) - this.dragStartOffsetY);
            const step: PortraitExpandDragStepResult = resolvePortraitExpandDragStep(this.bounds, this.dragStartH, dy);
            if ((step.hitMinBound && !this.lastHitMin) || (step.hitMaxBound && !this.lastHitMax)) {
              Haptics.tick();
            }
            this.lastHitMin = step.hitMinBound;
            this.lastHitMax = step.hitMaxBound;
            if (Math.abs(step.stageH - this.lastStageH) >= 0.25 || ((step.hitMinBound || step.hitMaxBound) && step.stageH !== this.lastStageH)) {
              this.lastStageH = step.stageH;
              this.onExpandDragUpdate(step.stageH);
            }
          })
          .onActionEnd((e: GestureEvent) => {
            const velY: number = Number.isFinite(e.velocityY) ? e.velocityY : 0;
            const fin: PortraitExpandDragFinishResult = resolvePortraitExpandDragFinish(
              this.bounds,
              this.lastStageH,
              this.dragStartH,
              velY,
              this.dragWasExpanded
            );
            this.localDragging = false;
            this.pressed = false;
            this.onExpandDragEnd(fin.targetExpanded, fin.changed, velY);
          })
          .onActionCancel(() => {
            this.localDragging = false;
            this.pressed = false;
            this.onExpandDragCancel();
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.pressed = false;
            this.localDragging = false;
            Haptics.tick();
            this.onToggle();
          })
      )
    )
  }
}
