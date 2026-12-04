import { Haptics } from './Haptics';
import { Mat } from './Mat';
import { Motion, MOTION_VIVID } from './Motion';
import { Tokens } from './Tokens';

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
  @Prop options: SegmentOption[] = [];
  @Prop @Watch('onSelectedChange') selected: string = '';
  @Prop @Watch('onDragProgressChange') dragProgress: number = -1;
  @Prop disabled: boolean = false;
  @Prop compact: boolean = false;
  @Prop floatingGlass: boolean = false;
  @Prop inMaterialScope: boolean = true;
  onSelect: (id: string) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private thumbX: number = 0;
  @State private thumbW: number = 0;
  @State private thumbH: number = 0;
  @State private thumbReady: boolean = false;
  @State private pressingId: string = '';

  private boxes: Map<string, SegBox> = new Map<string, SegBox>();

  private syncThumb(animate: boolean): void {
    const box: SegBox | undefined = this.boxes.get(this.selected);
    if (box === undefined || box.w <= 0) {
      return;
    }
    if (!animate || !this.thumbReady) {
      this.thumbX = box.x;
      this.thumbW = box.w;
      this.thumbH = box.h;
      this.thumbReady = true;
      return;
    }
    this.getUIContext().animateTo(Motion.flagshipSnappy(), () => {
      this.thumbX = box.x;
      this.thumbW = box.w;
      this.thumbH = box.h;
    });
  }

  private onSelectedChange(): void {
    if (this.dragProgress >= 0 && Motion.isFlagship(this.motionMode)) {
      return;
    }
    this.syncThumb(Motion.isFlagship(this.motionMode));
  }

  private onDragProgressChange(): void {
    if (!Motion.isFlagship(this.motionMode)) {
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
    if (this.dragProgress >= 0 && Motion.isFlagship(this.motionMode) && this.options.length > 0) {
      const nearest: number = Math.max(0, Math.min(this.options.length - 1, Math.round(this.dragProgress)));
      return this.options[nearest].id;
    }
    return this.selected;
  }

  private hPad(): number {
    return this.compact ? 11 : 14;
  }

  private vPad(): number {
    if (this.floatingGlass) {
      return this.compact ? 6.5 : 7.5;
    }
    return this.compact ? 5.5 : 6.5;
  }

  private trackBg(): ResourceColor {
    if (this.floatingGlass) {
      return Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality);
    }
    return this.themeDark ? '#20FFFFFF' : '#100F172A';
  }

  private trackBorder(): BorderOptions {
    if (this.floatingGlass) {
      return Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality);
    }
    const b: BorderOptions = {
      width: 0.5,
      color: this.themeDark ? '#24FFFFFF' : '#120F172A'
    };
    return b;
  }

  build() {
    if (Motion.isFlagship(this.motionMode)) {
      Stack({ alignContent: Alignment.Start }) {
        if (this.thumbReady && this.thumbW > 0) {
          Row()
            .width(this.thumbW)
            .height(this.thumbH > 0 ? this.thumbH : 30)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .shadow({ radius: 10, color: Tokens.accentGlow, offsetY: 2 })
            .translate({ x: this.thumbX })
            .animation(null)
            .scale({
              x: this.pressingId === this.selected ? 0.95 : 1,
              y: this.pressingId === this.selected ? 0.95 : 1
            })
            .animation(Motion.flagshipSnappy())
            .hitTestBehavior(HitTestMode.None)
        }

        Row({ space: 2 }) {
          ForEach(this.options, (opt: SegmentOption) => {
            Text(opt.label)
              .fontSize(this.compact ? Tokens.fsCaption : Tokens.fsFoot)
              .fontWeight(this.visualSelectedId() === opt.id ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.visualSelectedId() === opt.id
                ? Tokens.accentInk
                : (this.floatingGlass
                  ? Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality)
                  : (this.themeDark ? '#A0A9B8' : '#61666D')))
              .padding({
                left: this.hPad(),
                right: this.hPad(),
                top: this.vPad(),
                bottom: this.vPad()
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor(!this.thumbReady && this.visualSelectedId() === opt.id
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Color.Transparent)
              .scale({
                x: this.pressingId === opt.id && this.visualSelectedId() !== opt.id ? 0.93 : 1,
                y: this.pressingId === opt.id && this.visualSelectedId() !== opt.id ? 0.93 : 1
              })
              .animation(Motion.flagshipSnappy())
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
                    if (opt.id === this.selected && this.dragProgress < 0) {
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
          }, (opt: SegmentOption) => opt.id)
        }
        .alignItems(VerticalAlign.Center)
      }
      .padding(4)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.trackBg())
      .backgroundEffect(this.floatingGlass ? Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality) : undefined)
      .border(this.trackBorder())
      .shadow(this.floatingGlass ? Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality) : undefined)
      .systemMaterial(this.floatingGlass ? Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality) : Mat.empty())
      .opacity(this.disabled ? 0.6 : 1)
    } else if (this.floatingGlass) {
      Row({ space: 2 }) {
        ForEach(this.options, (opt: SegmentOption) => {
          Text(opt.label)
            .fontSize(this.compact ? Tokens.fsCaption : Tokens.fsFoot)
            .fontWeight(this.selected === opt.id ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected === opt.id
              ? Tokens.accentInk
              : Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
            .backgroundColor(this.selected === opt.id
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Color.Transparent)
            .borderRadius(Tokens.rPill)
            .padding({
              left: this.hPad(),
              right: this.hPad(),
              top: this.vPad(),
              bottom: this.vPad()
            })
            .opacity(this.disabled ? 0.65 : 1)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              if (this.disabled || this.selected === opt.id) {
                return;
              }
              Haptics.tick();
              this.onSelect(opt.id);
            })
        }, (opt: SegmentOption) => opt.id)
      }
      .padding(4)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality))
      .border(Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: 2 }) {
        ForEach(this.options, (opt: SegmentOption) => {
          Text(opt.label)
            .fontSize(this.compact ? Tokens.fsCaption : Tokens.fsFoot)
            .fontWeight(this.selected === opt.id ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected === opt.id ? Tokens.accentInk : Tokens.dim)
            .backgroundColor(this.selected === opt.id ? Tokens.accent : Color.Transparent)
            .borderRadius(Tokens.rPill)
            .padding({
              left: this.hPad(),
              right: this.hPad(),
              top: this.vPad(),
              bottom: this.vPad()
            })
            .opacity(this.disabled ? 0.65 : 1)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              if (this.disabled || this.selected === opt.id) {
                return;
              }
              Haptics.tick();
              this.onSelect(opt.id);
            })
        }, (opt: SegmentOption) => opt.id)
      }
      .padding(4)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.trackBg())
      .border(this.trackBorder())
      .alignItems(VerticalAlign.Center)
    }
  }
}
