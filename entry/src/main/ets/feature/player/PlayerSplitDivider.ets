import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SplitDragStepResult,
  geoFormatSplitRatioText,
  normalizeDualSplitRatio
} from './PlayerLayoutGeometry';

/** 持久化下方双栏评论区比例并同步 AppStorage（供 PlayerPage 拖拽收尾与双击重置共享） */
export function persistDualSplitRatioPref(finalRatio: number, snappedToDefault: boolean, notifyReset: boolean = false): number {
  const nextRatio: number = snappedToDefault ? 0 : normalizeDualSplitRatio(finalRatio);
  AppStorage.setOrCreate(StorageKeys.PLAYER_DUAL_SPLIT_RATIO, nextRatio);
  const cfg: AppSettings = PrefsStore.settings();
  if (Math.abs(cfg.playerDualSplitRatio - nextRatio) > 0.0005) {
    cfg.playerDualSplitRatio = nextRatio;
    PrefsStore.saveSettings(cfg);
  }
  if (notifyReset) {
    Haptics.soft();
    Toast.playerInfo('已恢复默认下方双栏比例（48% : 52%）');
  }
  return nextRatio;
}

/**
 * 大屏（三折叠展开态 / 平板 / 2in1）左右分栏可拖动分隔手柄（供点播 `PlayerPage` 与直播 `LivePlayerPage` 复用）：
 * - 零缝隙跨骑在视频舞台与右栏交界线上（28vp 触控热区垂直居中，避让视频顶/底控键与右栏页签）；
 * - 按住即刻高亮并呈现全高分割参考线与实时比例胶囊（例如 `68% : 32%`），左右滑动顺滑调比例；
 * - 回拖靠近官方默认比例自动触发微震磁吸归位，双击手柄一键恢复官方默认比例。
 */
@Component
export struct PlayerSplitResizeHandle {
  @Prop handleId: string = 'player_split_resize_handle';
  @Prop stageWidth: number = 640;
  @Prop winWidth: number = 1060;
  @Prop winHeight: number = 740;
  @Prop topInset: number = 38;
  /** 下方双栏等局部信息面板场景的顶部避让高度（vp，>0 时手柄与提示胶囊自动避让页签/排序顶栏并按面板真实高度定位） */
  @Prop contentTopSafe: number = 0;
  @Prop themeDark: boolean = false;
  @Prop isDefaultRatio: boolean = true;
  @Prop hintText: string = '';
  @Prop a11yText: string = '';
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  resolveDragStep: (startStageW: number, deltaX: number, hasLeftDefaultDetent: boolean) => SplitDragStepResult =
    (startStageW: number, _deltaX: number, hasLeftDefaultDetent: boolean): SplitDragStepResult => {
      return {
        stageW: startStageW,
        ratio: 0,
        snappedToDefault: true,
        hitMinBound: false,
        hitMaxBound: false,
        hasLeftDefaultDetent: hasLeftDefaultDetent,
        leftPct: 68,
        rightPct: 32
      };
    };
  onResizeStart: () => void = () => {};
  onResizeUpdate: (stageW: number, ratio: number, snappedToDefault: boolean) => void = () => {};
  onResizeEnd: (finalRatio: number, snappedToDefault: boolean) => void = () => {};
  onResizeCancel: () => void = () => {};
  onResizeReset: () => void = () => {};

  @State private pressed: boolean = false;
  @State private dragging: boolean = false;
  @State private tipVisible: boolean = false;
  @State private dragSnappedDefault: boolean = false;

  private dragStartStageW: number = 0;
  private dragStartGlobalX: number = Number.NaN;
  private dragStartOffsetX: number = 0;
  private hasLeftDefaultDetent: boolean = false;
  private lastHitMinBound: boolean = false;
  private lastHitMaxBound: boolean = false;
  private lastDragRatio: number = 0;
  private tipTimer: number = -1;

  aboutToDisappear(): void {
    this.clearTipTimer();
    this.pressed = false;
    this.dragging = false;
    this.tipVisible = false;
  }

  private clearTipTimer(): void {
    if (this.tipTimer >= 0) {
      clearTimeout(this.tipTimer);
      this.tipTimer = -1;
    }
  }

  private flashHintTip(durationMs: number = 1800): void {
    this.clearTipTimer();
    this.tipVisible = true;
    this.tipTimer = setTimeout(() => {
      this.tipTimer = -1;
      this.tipVisible = false;
    }, durationMs);
  }

  private extractGlobalX(e: GestureEvent): number {
    if (e.fingerList !== undefined && e.fingerList.length > 0) {
      const f: FingerInfo | undefined = e.fingerList[0];
      if (f !== undefined && Number.isFinite(f.globalX) && (f.globalX > 0 || f.globalY > 0)) {
        return f.globalX;
      }
    }
    return Number.NaN;
  }

  private effectiveAreaHeight(): number {
    if (this.contentTopSafe > 0) {
      return this.winHeight > 80 ? this.winHeight : 360;
    }
    return this.winHeight > 200 ? this.winHeight : 720;
  }

  private hitZoneHeight(): number {
    const h: number = this.effectiveAreaHeight();
    if (this.contentTopSafe > 0) {
      const avail: number = Math.max(72, h - this.contentTopSafe - 16);
      return Math.max(72, Math.min(180, Math.round(avail * 0.56)));
    }
    return Math.max(112, Math.min(240, Math.round(h * 0.36)));
  }

  private handleTopY(): number {
    const h: number = this.effectiveAreaHeight();
    const hitH: number = this.hitZoneHeight();
    if (this.contentTopSafe > 0) {
      const maxTop: number = Math.max(0, h - hitH);
      const minTop: number = Math.min(maxTop, this.contentTopSafe + 6);
      const centered: number = Math.round(this.contentTopSafe + (h - this.contentTopSafe - hitH) * 0.5);
      return Math.max(minTop, Math.min(maxTop, centered));
    }
    return Math.round((h - hitH) * 0.5);
  }

  private isActiveVisual(): boolean {
    return this.pressed || this.dragging;
  }

  private hudPillX(): number {
    const safeWinW: number = this.winWidth > 200 ? this.winWidth : 840;
    const estW: number = this.dragging ? 150 : 196;
    const rawX: number = Math.round(this.stageWidth - estW * 0.5);
    return Math.max(12, Math.min(safeWinW - estW - 12, rawX));
  }

  private hudPillY(): number {
    const safeWinH: number = this.effectiveAreaHeight();
    if (this.contentTopSafe > 0) {
      const centerY: number = Math.round(this.handleTopY() + this.hitZoneHeight() * 0.5);
      return Math.max(this.contentTopSafe + 8, Math.min(Math.max(8, safeWinH - 64), centerY - 78));
    }
    const centerY: number = Math.round(safeWinH * 0.5);
    return Math.max(this.topInset + 16, centerY - 78);
  }

  private showDefaultBadge(): boolean {
    return this.dragging ? this.dragSnappedDefault : this.isDefaultRatio;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 1. 按住 / 拖动时的全高强调色分割参考线
      if (this.isActiveVisual()) {
        Row()
          .width(2)
          .height('100%')
          .backgroundColor(this.pal.accent)
          .opacity(this.dragging ? 0.85 : 0.55)
          .position({ x: Math.max(0, Math.round(this.stageWidth) - 1), y: 0 })
          .hitTestBehavior(HitTestMode.None)
      }

      // 2. 实时分栏比例浮层胶囊（按住、拖动或轻点手柄时展示）
      if (this.isActiveVisual() || this.tipVisible) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(geoFormatSplitRatioText(this.stageWidth, this.winWidth))
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .maxLines(1)
            if (this.showDefaultBadge()) {
              Text('默认')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#29FFFFFF')
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)

          if (!this.dragging) {
            Text(this.hintText !== '' ? this.hintText : '按住左右拖动调比例 · 双击重置')
              .fontSize(10.5)
              .fontColor('#CCFFFFFF')
              .maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .backgroundColor('#E014171D')
        .border({ width: 0.75, color: '#38FFFFFF' })
        .shadow({ radius: 14, color: '#48000000', offsetX: 0, offsetY: 4 })
        .position({ x: this.hudPillX(), y: this.hudPillY() })
        .hitTestBehavior(HitTestMode.None)
      }

      // 3. 跨骑分栏接缝的垂直居中触控手柄（宽 28vp，左侧落入视频边缘防误触区、右侧落入面板留白区）
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(this.isActiveVisual() ? 3.5 : 3)
            .height(this.isActiveVisual() ? 24 : 18)
            .borderRadius(2)
            .backgroundColor(this.isActiveVisual() ? this.pal.accent : '#E6FFFFFF')
        }
        .width(this.isActiveVisual() ? 18 : 14)
        .height(this.isActiveVisual() ? 62 : 50)
        .borderRadius(this.isActiveVisual() ? 9 : 7)
        .backgroundColor(this.isActiveVisual()
          ? '#E614171D'
          : (this.themeDark ? '#CC252932' : '#C4181C22'))
        .border({
          width: this.isActiveVisual() ? 1.25 : 0.75,
          color: this.isActiveVisual()
            ? this.pal.accent
            : (this.themeDark ? '#42FFFFFF' : '#2EFFFFFF')
        })
        .shadow({
          radius: this.isActiveVisual() ? 12 : 6,
          color: this.isActiveVisual() ? '#59000000' : '#38000000',
          offsetX: 0,
          offsetY: this.isActiveVisual() ? 2 : 1
        })
        .animation({ duration: Motion.scaleDuration(140, this.animationSpeed, 55), curve: Curve.EaseOut })
      }
      .id(this.handleId)
      .accessibilityText(this.a11yText !== '' ? this.a11yText : '分栏比例调节条，按住左右拖动可调整视频与评论区宽度，双击恢复默认比例')
      .width(28)
      .height(this.hitZoneHeight())
      .position({
        x: Math.round(this.stageWidth - 14),
        y: this.handleTopY()
      })
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) {
          this.clearTipTimer();
          this.tipVisible = false;
          if (!this.pressed) {
            this.pressed = true;
            Haptics.tick();
          }
        } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
          if (!this.dragging) {
            this.pressed = false;
          }
        }
      })
      .gesture(
        GestureGroup(GestureMode.Exclusive,
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 3 })
            .onActionStart((e: GestureEvent) => {
              this.clearTipTimer();
              this.tipVisible = false;
              this.dragging = true;
              this.pressed = true;
              this.dragStartStageW = this.stageWidth;
              this.dragStartGlobalX = this.extractGlobalX(e);
              this.dragStartOffsetX = Number.isFinite(e.offsetX) ? e.offsetX : 0;
              this.hasLeftDefaultDetent = !this.isDefaultRatio;
              this.dragSnappedDefault = this.isDefaultRatio;
              this.lastHitMinBound = false;
              this.lastHitMaxBound = false;
              this.lastDragRatio = this.isDefaultRatio
                ? 0
                : (this.winWidth > 100 ? (this.stageWidth / this.winWidth) : 0);
              this.onResizeStart();
            })
            .onActionUpdate((e: GestureEvent) => {
              const curGx: number = this.extractGlobalX(e);
              const dx: number = (Number.isFinite(this.dragStartGlobalX) && Number.isFinite(curGx))
                ? (curGx - this.dragStartGlobalX)
                : ((Number.isFinite(e.offsetX) ? e.offsetX : 0) - this.dragStartOffsetX);
              const step: SplitDragStepResult = this.resolveDragStep(
                this.dragStartStageW,
                dx,
                this.hasLeftDefaultDetent
              );
              if (step.snappedToDefault && !this.dragSnappedDefault) {
                Haptics.tick();
              } else if ((step.hitMinBound && !this.lastHitMinBound) || (step.hitMaxBound && !this.lastHitMaxBound)) {
                Haptics.tick();
              }
              this.hasLeftDefaultDetent = step.hasLeftDefaultDetent;
              this.dragSnappedDefault = step.snappedToDefault;
              this.lastHitMinBound = step.hitMinBound;
              this.lastHitMaxBound = step.hitMaxBound;
              this.lastDragRatio = step.ratio;
              this.onResizeUpdate(step.stageW, step.ratio, step.snappedToDefault);
            })
            .onActionEnd(() => {
              const finalRatio: number = this.lastDragRatio;
              const snapped: boolean = this.dragSnappedDefault;
              this.dragging = false;
              this.pressed = false;
              this.onResizeEnd(finalRatio, snapped);
            })
            .onActionCancel(() => {
              this.dragging = false;
              this.pressed = false;
              this.onResizeCancel();
            }),
          TapGesture({ count: 2 })
            .onAction(() => {
              this.clearTipTimer();
              this.pressed = false;
              this.dragging = false;
              this.onResizeReset();
              this.flashHintTip(1400);
            }),
          TapGesture({ count: 1 })
            .onAction(() => {
              this.pressed = false;
              this.flashHintTip(1800);
            })
        )
      )
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
