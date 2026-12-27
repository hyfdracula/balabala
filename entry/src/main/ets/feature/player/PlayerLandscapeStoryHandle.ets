import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette } from '../../common/Tokens';
import {
  playerResolveLandscapeStoryHandlePull,
  PlayerLandscapeStoryHandlePullOutcome
} from './PlayerFsOrientSwitchRules';
import { PORTRAIT_EXPAND_HANDLE_HEIGHT_VP } from './PlayerPortraitExpandRules';

/**
 * 横屏视频普通播放信息区顶缘「下拉进入竖屏观看」轻量化拉手按钮（#631 x #582 x #751）：
 * - 与竖屏视频下拉放大拉手（PlayerPortraitExpandHandle）保持完全一致的 16vp 轻量化视觉语法与平直顶缘，
 *   无需开启 Story 自动模式，也不与顶栏「竖屏刷」按钮互斥，控条自动隐藏后依然常驻可触发；
 * - 支持两种自然操作：轻点直接进入 Story 竖屏观看，或按住下拉越过阈值松手进入（拉回取消），
 *   下拉过程复用视频舞台中区 HUD 反馈与线性马达触感确认，浅色/深色/OLED 纯黑均清晰可辨。
 */
@Component
export struct PlayerLandscapeStoryHandle {
  @Prop handleId: string = 'player_landscape_story_handle';

  onPullStart: () => void = () => {};
  onPullUpdate: (hudText: string, armed: boolean) => void = () => {};
  onPullEnd: (armed: boolean) => void = () => {};
  onPullCancel: () => void = () => {};
  onTapEnterStory: () => void = () => {};

  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @State private pressed: boolean = false;
  @State private dragging: boolean = false;
  @State private pullArmed: boolean = false;
  @State private pullShiftVp: number = 0;

  private dragStartGlobalY: number = Number.NaN;
  private dragStartOffsetY: number = 0;
  private hadPullProgress: boolean = false;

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
    return this.pressed || this.dragging;
  }

  private resetLocalDrag(): void {
    this.pressed = false;
    this.dragging = false;
    this.pullArmed = false;
    this.pullShiftVp = 0;
    this.dragStartGlobalY = Number.NaN;
    this.dragStartOffsetY = 0;
    this.hadPullProgress = false;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(15)
        .maxFontScale(1.1)
        .fontColor([this.isActiveVisual() ? this.pal.accent : this.pal.dim2])
        .opacity(this.isActiveVisual() ? 0.95 : 0.72)
        .translate({ y: this.pullShiftVp })
        .scale({
          x: this.pullArmed ? 1.18 : (this.isActiveVisual() ? 1.12 : 1.0),
          y: this.pullArmed ? 1.18 : (this.isActiveVisual() ? 1.12 : 1.0)
        })
        .animation(this.dragging
          ? null
          : { duration: Motion.scaleDuration(160, this.animationSpeed, 60), curve: Curve.EaseOut })
    }
    .id(this.handleId)
    .accessibilityText('下拉或轻点进入竖屏观看')
    .width('100%')
    .height(PORTRAIT_EXPAND_HANDLE_HEIGHT_VP)
    .padding({ top: 3, bottom: 0 })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        if (!this.dragging) {
          this.pressed = false;
        }
      }
    })
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 3 })
          .onActionStart((e: GestureEvent) => {
            this.dragging = true;
            this.pressed = true;
            this.pullArmed = false;
            this.pullShiftVp = 0;
            this.hadPullProgress = false;
            this.dragStartGlobalY = this.extractGlobalY(e);
            this.dragStartOffsetY = Number.isFinite(e.offsetY) ? e.offsetY : 0;
            this.onPullStart();
          })
          .onActionUpdate((e: GestureEvent) => {
            const curGy: number = this.extractGlobalY(e);
            const dy: number = (Number.isFinite(this.dragStartGlobalY) && Number.isFinite(curGy))
              ? (curGy - this.dragStartGlobalY)
              : ((Number.isFinite(e.offsetY) ? e.offsetY : 0) - this.dragStartOffsetY);
            if (dy > 4) {
              this.hadPullProgress = true;
            }
            const res: PlayerLandscapeStoryHandlePullOutcome = playerResolveLandscapeStoryHandlePull(
              dy,
              this.hadPullProgress
            );
            if (res.armed !== this.pullArmed) {
              this.pullArmed = res.armed;
              Haptics.tick();
            }
            this.pullShiftVp = res.pullShiftVp;
            this.onPullUpdate(res.shouldShowHud ? res.hudText : '', res.armed);
          })
          .onActionEnd(() => {
            const armedNow: boolean = this.pullArmed;
            this.resetLocalDrag();
            this.onPullEnd(armedNow);
          })
          .onActionCancel(() => {
            this.resetLocalDrag();
            this.onPullCancel();
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.resetLocalDrag();
            Haptics.tick();
            this.onTapEnterStory();
          })
      )
    )
  }
}
