import { Haptics } from './Haptics';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_STRENGTH_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  resolveRegionGlassActive
} from './Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from './Motion';
import { computeSegmentScrollTarget } from './SlidingSegmentHelpers';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

export interface SegmentOption {
  id: string;
  label: string;
}

interface SegBox {
  x: number;
  w: number;
  h: number;
}

/**
 * 旗舰实体分段弹性滑块（移植自 Agent Mobile）：
 * - 实测每项宽高与横坐标，通过 springSnappy 弹性滑移并自适应伸展收缩，快速连点继承瞬时速度；
 * - floatingGlass=true 时作为顶栏悬浮液态玻璃胶囊呈现（Navigation 标题栏内自动激活 API 26 原生 ImmersiveMaterial）。
 */
@Component
export struct SlidingSegment {
  @Prop @Watch('onOptionsChange') options: SegmentOption[] = [];
  @Prop @Watch('onSelectedChange') selected: string = '';
  @Prop @Watch('onDragProgressChange') dragProgress: number = -1;
  @Prop disabled: boolean = false;
  @Prop compact: boolean = false;
  @Prop floatingGlass: boolean = false;
  @Prop stableGlass: boolean = false;
  @Prop ignoreTopBarRegion: boolean = false;
  @Prop glassOpacity: number = 1;
  @Prop glassScale: number = 1;
  @Prop interactionDisabled: boolean = false;
  @Prop scrollable: boolean = false;
  @Prop inMaterialScope: boolean = true;
  @Prop capsuleWidth: number = 0;
  @Prop equalWidth: boolean = false;
  @Prop sizePreset: string = '';
  @Prop @Watch('onBadgeCountsChange') badgeCounts: number[] = [];
  @Prop showBadgeCount: boolean = false;
  onSelect: (id: string) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('windowRotating') windowRotating: boolean = false;

  @State private thumbX: number = 0;
  @State private thumbW: number = 0;
  @State private thumbH: number = 0;
  @State private thumbReady: boolean = false;
  @State private pressingId: string = '';
  @State private viewportW: number = 0;
  @State private viewportH: number = 0;
  @State private canScrollLeft: boolean = false;
  @State private canScrollRight: boolean = false;
  @State private badgeRev: number = 0;

  private boxes: Map<string, SegBox> = new Map<string, SegBox>();
  private barScroller: Scroller = new Scroller();
  private contentW: number = 0;
  private lastScrollTargetX: number = -1;
  private lastScrollAnimUntilMs: number = 0;

  private isThumbInstant(): boolean {
    return this.windowRotating || (this.dragProgress >= 0 && !this.scrollable);
  }

  private thumbAnimParam(): AnimateParam {
    if (Motion.isFlagship(this.motionMode)) {
      return Motion.segmentThumbSpring(this.animationSpeed);
    }
    return {
      duration: Motion.scaleDuration(280, this.animationSpeed, 95),
      curve: Motion.smoothDecelFor(this.animationSpeed),
      expectedFrameRateRange: Motion.smoothFrameRate()
    };
  }

  private currentScrollX(): number {
    try {
      const off = this.barScroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.xOffset)) {
        return off.xOffset;
      }
    } catch (_e) {
    }
    return 0;
  }

  private scrollSelectedIntoView(box: SegBox, animate: boolean): void {
    if (!this.scrollable || this.viewportW <= 20 || this.contentW <= 0) {
      return;
    }
    const now: number = Date.now();
    const curX: number = (this.lastScrollTargetX >= 0 && now < this.lastScrollAnimUntilMs)
      ? this.lastScrollTargetX
      : this.currentScrollX();
    const targetX: number | null = computeSegmentScrollTarget({
      itemX: box.x,
      itemW: box.w,
      viewportW: this.viewportW,
      contentW: this.contentW,
      trackPad: this.trackPad(),
      currentScrollX: curX
    });
    if (targetX === null) {
      return;
    }
    if (animate && this.lastScrollTargetX >= 0 && now < this.lastScrollAnimUntilMs &&
      Math.abs(targetX - this.lastScrollTargetX) <= 2) {
      return;
    }
    const scrollDurMs: number = Motion.scaleDuration(240, this.animationSpeed, 95);
    this.lastScrollTargetX = targetX;
    this.lastScrollAnimUntilMs = animate ? (now + scrollDurMs + 40) : 0;
    try {
      this.barScroller.scrollTo({
        xOffset: targetX,
        yOffset: 0,
        animation: animate
          ? { duration: scrollDurMs, curve: Motion.smoothDecelFor(this.animationSpeed), canOverScroll: false }
          : false
      });
    } catch (_e) {
    }
  }

  private syncThumb(animate: boolean): void {
    const box: SegBox | undefined = this.boxes.get(this.selected);
    if (box === undefined || box.w <= 0) {
      return;
    }
    this.scrollSelectedIntoView(box, animate && this.thumbReady);
    this.thumbX = box.x;
    this.thumbW = box.w;
    this.thumbH = box.h;
    if (!this.thumbReady) {
      this.thumbReady = true;
    }
  }

  private onSelectedChange(): void {
    if (this.dragProgress >= 0 && !this.scrollable) {
      return;
    }
    this.syncThumb(true);
  }

  private onBadgeCountsChange(): void {
    this.badgeRev += 1;
  }

  private badgeCountAt(idx: number): number {
    if (this.badgeRev < 0 || idx < 0 || idx >= this.badgeCounts.length) {
      return 0;
    }
    const v: number = this.badgeCounts[idx];
    return Number.isFinite(v) && v > 0 ? Math.floor(v) : 0;
  }

  private badgeLabelAt(idx: number): string {
    const cnt: number = this.badgeCountAt(idx);
    if (cnt <= 0) {
      return '';
    }
    return cnt > 99 ? '99+' : String(cnt);
  }

  private onOptionsChange(): void {
    const validIds: Set<string> = new Set<string>();
    for (let i = 0; i < this.options.length; i++) {
      validIds.add(this.options[i].id);
    }
    const stale: string[] = [];
    this.boxes.forEach((_v: SegBox, k: string) => {
      if (!validIds.has(k)) {
        stale.push(k);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.boxes.delete(stale[i]);
    }
    this.syncThumb(false);
    this.updateScrollEdgeHints();
  }

  private edgeFadeSolidColor(): string {
    if (this.floatingGlass) {
      return this.themeDark ? '#CC1B1F28' : '#E0F5F7FA';
    }
    return this.themeDark ? '#E0242A36' : '#E8EEF1F5';
  }

  private edgeFadeClearColor(): string {
    if (this.floatingGlass) {
      return this.themeDark ? '#001B1F28' : '#00F5F7FA';
    }
    return this.themeDark ? '#00242A36' : '#00EEF1F5';
  }

  private updateScrollEdgeHints(): void {
    if (!this.scrollable || this.viewportW <= 20 || this.contentW <= 0) {
      if (this.canScrollLeft) {
        this.canScrollLeft = false;
      }
      if (this.canScrollRight) {
        this.canScrollRight = false;
      }
      return;
    }
    const innerViewW: number = Math.max(0, this.viewportW - this.trackPad() * 2);
    const maxScroll: number = this.contentW - innerViewW;
    if (maxScroll <= 3) {
      if (this.canScrollLeft) {
        this.canScrollLeft = false;
      }
      if (this.canScrollRight) {
        this.canScrollRight = false;
      }
      return;
    }
    let scrollX: number = 0;
    try {
      const off = this.barScroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.xOffset)) {
        scrollX = off.xOffset;
      }
    } catch (_e) {
    }
    const nextLeft: boolean = scrollX > 3;
    const nextRight: boolean = (maxScroll - scrollX) > 3;
    if (this.canScrollLeft !== nextLeft) {
      this.canScrollLeft = nextLeft;
    }
    if (this.canScrollRight !== nextRight) {
      this.canScrollRight = nextRight;
    }
  }

  private onDragProgressChange(): void {
    if (this.scrollable) {
      return;
    }
    if (this.dragProgress < 0) {
      this.syncThumb(true);
      return;
    }
    const count: number = this.options.length;
    if (count <= 0) {
      return;
    }
    const clamped: number = Math.max(0, Math.min(count - 1, this.dragProgress));
    const leftIdx: number = Math.floor(clamped);
    const rightIdx: number = Math.min(count - 1, leftIdx + 1);
    const frac: number = clamped - leftIdx;
    const leftBox: SegBox | undefined = this.boxes.get(this.options[leftIdx].id);
    if (leftBox === undefined || leftBox.w <= 0) {
      return;
    }
    const rightBox: SegBox | undefined = this.boxes.get(this.options[rightIdx].id);
    const targetRight: SegBox = (rightBox !== undefined && rightBox.w > 0) ? rightBox : leftBox;
    this.thumbX = leftBox.x + (targetRight.x - leftBox.x) * frac;
    this.thumbW = leftBox.w + (targetRight.w - leftBox.w) * frac;
    this.thumbH = leftBox.h + (targetRight.h - leftBox.h) * frac;
    this.thumbReady = true;
  }

  private visualSelectedId(): string {
    if (this.dragProgress >= 0 && !this.scrollable && this.options.length > 0) {
      const nearest: number = Math.max(0, Math.min(this.options.length - 1, Math.round(this.dragProgress)));
      return this.options[nearest].id;
    }
    return this.selected;
  }

  private resolvedFontSize(): number {
    if (this.sizePreset === 'fill') {
      return Tokens.fsFoot;
    }
    if (this.sizePreset === 'standard') {
      return Tokens.fsCaption;
    }
    if (this.sizePreset === 'compact') {
      return 11.5;
    }
    if (this.sizePreset === 'mini') {
      return 11;
    }
    return this.compact ? Tokens.fsCaption : Tokens.fsFoot;
  }

  private hPad(): number {
    if (this.equalWidth) {
      return this.sizePreset === 'mini' ? 1 : 2;
    }
    if (this.sizePreset === 'fill') {
      return 13;
    }
    if (this.sizePreset === 'standard') {
      return 11;
    }
    if (this.sizePreset === 'compact') {
      return 8.5;
    }
    if (this.sizePreset === 'mini') {
      return 6;
    }
    return this.compact ? 11 : 14;
  }

  private vPad(): number {
    if (this.sizePreset === 'fill') {
      return 7;
    }
    if (this.sizePreset === 'standard') {
      return 6.5;
    }
    if (this.sizePreset === 'compact') {
      return 5.5;
    }
    if (this.sizePreset === 'mini') {
      return 4.5;
    }
    if (this.floatingGlass) {
      return this.compact ? 6.5 : 7.5;
    }
    return this.compact ? 5.5 : 6.5;
  }

  private trackPad(): number {
    if (this.sizePreset === 'mini') {
      return 3;
    }
    if (this.sizePreset === 'compact') {
      return 3.5;
    }
    return 4;
  }

  private itemGap(): number {
    if (this.sizePreset === 'mini') {
      return 1;
    }
    if (this.sizePreset === 'compact') {
      return 1.5;
    }
    return 2;
  }

  private resolvedTrackWidth(): Length | undefined {
    if (this.capsuleWidth > 0) {
      return this.capsuleWidth;
    }
    return this.equalWidth ? '100%' : undefined;
  }

  private isEffectiveGlass(): boolean {
    if (this.stableGlass || this.ignoreTopBarRegion) {
      return this.hdsOn;
    }
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private trackBg(): ResourceColor {
    if (this.floatingGlass) {
      return Mat.floatingBg(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality);
    }
    return this.themeDark ? '#20FFFFFF' : '#100F172A';
  }

  private trackBorder(): BorderOptions {
    if (this.floatingGlass) {
      return Mat.floatingBorder(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength);
    }
    const b: BorderOptions = {
      width: 0.5,
      color: this.themeDark ? '#24FFFFFF' : '#120F172A'
    };
    return b;
  }

  @Builder
  segmentContent() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.thumbReady && this.thumbW > 0) {
        Row()
          .width(this.thumbW)
          .height(this.thumbH > 0 ? this.thumbH : 30)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .shadow(Motion.isFlagship(this.motionMode) ? { radius: 10, color: this.pal.accentGlow, offsetY: 2 } : undefined)
          .translate({ x: this.thumbX })
          .scale({
            x: this.pressingId === this.selected ? 0.95 : 1,
            y: this.pressingId === this.selected ? 0.95 : 1
          })
          .animation(this.isThumbInstant() ? null : this.thumbAnimParam())
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: this.itemGap() }) {
        ForEach(this.options, (opt: SegmentOption, idx: number) => {
          Stack({ alignContent: Alignment.TopEnd }) {
            if (this.showBadgeCount) {
              Row({ space: 4 }) {
                Text(opt.label)
                  .fontSize(this.resolvedFontSize())
                  .minFontSize(this.equalWidth && !this.scrollable ? 9 : this.resolvedFontSize())
                  .maxFontSize(this.resolvedFontSize())
                  .maxFontScale(1.2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Clip })
                  .textAlign(TextAlign.Center)
                  .fontWeight(this.visualSelectedId() === opt.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.visualSelectedId() === opt.id
                    ? this.pal.accentInk
                    : (this.floatingGlass
                      ? Mat.floatingFg(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, this.stableGlass, this.stableGlass ? this.playerGlassTier : undefined, this.stableGlass ? undefined : this.floatingGlassInvertMode)
                      : (this.themeDark ? '#A0A9B8' : '#61666D')))
                  .animation(this.isThumbInstant() ? null : Motion.fadeOpts(140, this.animationSpeed))

                if (this.badgeRev >= 0 && this.badgeCountAt(idx) > 0) {
                  Text(this.badgeLabelAt(idx))
                    .id('seg_badge_cnt_' + opt.id)
                    .fontSize(9.5)
                    .maxFontScale(1.15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.visualSelectedId() === opt.id ? '#EF4444' : '#FFFFFF')
                    .backgroundColor(this.visualSelectedId() === opt.id ? '#FFFFFF' : '#EF4444')
                    .constraintSize({ minWidth: 16 })
                    .height(16)
                    .textAlign(TextAlign.Center)
                    .padding({ left: 4.5, right: 4.5 })
                    .borderRadius(8)
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .width(this.equalWidth && !this.scrollable ? '100%' : undefined)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding({
                left: this.hPad(),
                right: (this.badgeRev >= 0 && this.badgeCountAt(idx) > 0) ? Math.max(7, this.hPad() - 3) : this.hPad(),
                top: this.vPad(),
                bottom: this.vPad()
              })
            } else {
              Text(opt.label)
                .fontSize(this.resolvedFontSize())
                .minFontSize(this.equalWidth && !this.scrollable ? 9 : this.resolvedFontSize())
                .maxFontSize(this.resolvedFontSize())
                .maxFontScale(1.2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Clip })
                .textAlign(TextAlign.Center)
                .width(this.equalWidth && !this.scrollable ? '100%' : undefined)
                .fontWeight(this.visualSelectedId() === opt.id ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.visualSelectedId() === opt.id
                  ? this.pal.accentInk
                  : (this.floatingGlass
                    ? Mat.floatingFg(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, this.stableGlass, this.stableGlass ? this.playerGlassTier : undefined, this.stableGlass ? undefined : this.floatingGlassInvertMode)
                    : (this.themeDark ? '#A0A9B8' : '#61666D')))
                .animation(this.isThumbInstant() ? null : Motion.fadeOpts(140, this.animationSpeed))
                .padding({
                  left: this.hPad(),
                  right: this.hPad(),
                  top: this.vPad(),
                  bottom: this.vPad()
                })

              if (this.badgeRev >= 0 && this.badgeCountAt(idx) > 0) {
                Row()
                  .id('seg_badge_dot_' + opt.id)
                  .width(7.5)
                  .height(7.5)
                  .borderRadius(3.75)
                  .backgroundColor('#EF4444')
                  .border({
                    width: 1.2,
                    color: this.visualSelectedId() === opt.id
                      ? '#FFFFFF'
                      : (this.themeDark ? '#242936' : '#F4F5F8')
                  })
                  .margin({ top: 3, right: 3.5 })
                  .hitTestBehavior(HitTestMode.None)
              }
            }
          }
          .layoutWeight(this.equalWidth && !this.scrollable ? 1 : 0)
          .borderRadius(Tokens.rPill)
          .backgroundColor(!this.thumbReady && this.visualSelectedId() === opt.id
            ? this.pal.accent
            : Color.Transparent)
          .scale({
            x: this.pressingId === opt.id && this.visualSelectedId() !== opt.id ? 0.93 : 1,
            y: this.pressingId === opt.id && this.visualSelectedId() !== opt.id ? 0.93 : 1
          })
          .animation(this.windowRotating ? null : this.thumbAnimParam())
          .onAreaChange((_oldVal: Area, newVal: Area) => {
            const x: number = Number(newVal.position.x);
            const w: number = Number(newVal.width);
            const h: number = Number(newVal.height);
            if (w > 0 && h > 0) {
              const prev: SegBox | undefined = this.boxes.get(opt.id);
              const changed: boolean = prev === undefined
                || Math.abs(prev.x - x) > 0.5
                || Math.abs(prev.w - w) > 0.5
                || Math.abs(prev.h - h) > 0.5;
              if (changed) {
                const nextBox: SegBox = { x: x, w: w, h: h };
                this.boxes.set(opt.id, nextBox);
                if (opt.id === this.selected && (this.dragProgress < 0 || this.scrollable)) {
                  this.syncThumb(this.thumbReady);
                }
              }
            }
          })
          .onTouch((e: TouchEvent) => {
            if (this.disabled) {
              return;
            }
            if (e.type === TouchType.Down) {
              this.pressingId = opt.id;
            } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
              if (this.pressingId === opt.id) {
                this.pressingId = '';
              }
            }
          })
          .onClick(() => {
            if (this.disabled || this.selected === opt.id) {
              return;
            }
            Haptics.tick();
            this.onSelect(opt.id);
          })
        }, (opt: SegmentOption) => opt.id + '|' + opt.label)
      }
      .width(this.equalWidth && !this.scrollable ? '100%' : undefined)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.equalWidth && !this.scrollable ? '100%' : undefined)
    .onAreaChange((_o: Area, n: Area) => {
      const w: number = Number(n.width);
      if (Number.isFinite(w) && w > 0 && Math.abs(w - this.contentW) > 0.5) {
        this.contentW = w;
        const cur: SegBox | undefined = this.boxes.get(this.selected);
        if (cur !== undefined) {
          this.scrollSelectedIntoView(cur, false);
        }
        this.updateScrollEdgeHints();
      }
    })
  }

  build() {
    if (this.scrollable) {
      Stack({ alignContent: Alignment.Start }) {
        Stack({ alignContent: Alignment.Start }) {
          Scroll(this.barScroller) {
            this.segmentContent()
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .constraintSize({ maxWidth: '100%' })
          .padding(this.trackPad())
          .onDidScroll(() => {
            if (Date.now() >= this.lastScrollAnimUntilMs) {
              this.lastScrollTargetX = -1;
            }
            this.updateScrollEdgeHints();
          })
          .onAreaChange((_o: Area, n: Area) => {
            const w: number = Number(n.width);
            const h: number = Number(n.height);
            let changed: boolean = false;
            if (Number.isFinite(w) && w > 20 && Math.abs(w - this.viewportW) > 0.5) {
              this.viewportW = w;
              changed = true;
            }
            if (Number.isFinite(h) && h > 10 && Math.abs(h - this.viewportH) > 0.5) {
              this.viewportH = h;
              changed = true;
            }
            if (changed) {
              const cur: SegBox | undefined = this.boxes.get(this.selected);
              if (cur !== undefined) {
                this.scrollSelectedIntoView(cur, false);
              }
              this.updateScrollEdgeHints();
            }
          })

          if (this.canScrollLeft && this.viewportW > 28 && this.viewportH > 10) {
            Row()
              .width(18)
              .height(this.viewportH)
              .position({ x: 0, y: 0 })
              .linearGradient({
                direction: GradientDirection.Right,
                colors: [[this.edgeFadeSolidColor(), 0.0], [this.edgeFadeClearColor(), 1.0]]
              })
              .hitTestBehavior(HitTestMode.None)
          }

          if (this.canScrollRight && this.viewportW > 28 && this.viewportH > 10) {
            Row() {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(10)
                .fontColor([this.pal.accent])
                .opacity(0.85)
                .hitTestBehavior(HitTestMode.None)
            }
            .width(26)
            .height(this.viewportH)
            .padding({ right: 5 })
            .justifyContent(FlexAlign.End)
            .alignItems(VerticalAlign.Center)
            .position({ x: Math.max(0, this.viewportW - 26), y: 0 })
            .linearGradient({
              direction: GradientDirection.Right,
              colors: [[this.edgeFadeClearColor(), 0.0], [this.edgeFadeSolidColor(), 0.65], [this.edgeFadeSolidColor(), 1.0]]
            })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .constraintSize({ maxWidth: '100%' })
        .borderRadius(Tokens.rPill)
        .clip(true)
      }
      .constraintSize({ maxWidth: '100%' })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.trackBg())
      .backgroundEffect(this.floatingGlass ? Mat.floatingEffect(this.isEffectiveGlass(), this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength) : undefined)
      .border(this.trackBorder())
      .shadow(this.floatingGlass ? Mat.floatingShadow(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality) : undefined)
      .systemMaterial(this.floatingGlass ? Mat.capsule(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, this.stableGlass, this.stableGlass ? this.playerGlassTier : undefined, this.stableGlass ? undefined : this.floatingGlassInvertMode) : Mat.empty())
      .opacity(this.glassOpacity * (this.disabled ? 0.6 : 1))
      .scale({ x: this.glassScale, y: this.glassScale, centerX: '50%', centerY: '50%' })
      .hitTestBehavior(this.interactionDisabled ? HitTestMode.None : HitTestMode.Default)
      .enabled(!this.disabled && !this.interactionDisabled)
    } else {
      Stack({ alignContent: Alignment.Start }) {
        this.segmentContent()
      }
      .width(this.resolvedTrackWidth())
      .padding(this.trackPad())
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.trackBg())
      .backgroundEffect(this.floatingGlass ? Mat.floatingEffect(this.isEffectiveGlass(), this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength) : undefined)
      .border(this.trackBorder())
      .shadow(this.floatingGlass ? Mat.floatingShadow(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality) : undefined)
      .systemMaterial(this.floatingGlass ? Mat.capsule(this.isEffectiveGlass(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, this.stableGlass, this.stableGlass ? this.playerGlassTier : undefined, this.stableGlass ? undefined : this.floatingGlassInvertMode) : Mat.empty())
      .opacity(this.glassOpacity * (this.disabled ? 0.6 : 1))
      .scale({ x: this.glassScale, y: this.glassScale, centerX: '50%', centerY: '50%' })
      .hitTestBehavior(this.interactionDisabled ? HitTestMode.None : HitTestMode.Default)
      .enabled(!this.disabled && !this.interactionDisabled)
    }
  }
}
