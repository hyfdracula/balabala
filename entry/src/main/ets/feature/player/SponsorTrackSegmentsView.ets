import {
  SponsorBarPixelSpan,
  SponsorBarRenderSegment,
  buildSponsorCanvasSpans,
  sponsorBarSegmentsSignature
} from './PlayerSponsorBarRules';

/**
 * 播放页主进度条空降助手彩色片段叠加层（Canvas 零触控拦截）：
 * - 与 Slider 轨道中心严格对齐，厚度微超滑轨并附带暗色微衬边，避免与已播强调色/亮画面混色；
 * - 按实时播放进度自动在滑块圆点半径处切分挖空，绝不压盖白色滑块圆点；
 * - 全程 HitTestMode.None，不影响 Slider 点击与拖拽手势。
 */
@Component
export struct SponsorTrackSegmentsView {
  @Prop @Watch('onPropChange') segments: SponsorBarRenderSegment[] = [];
  @Prop @Watch('onPropChange') progressRatio: number = 0;
  @Prop @Watch('onPropChange') trackThickness: number = 3;
  @Prop @Watch('onPropChange') thumbRadius: number = 6;
  @Prop @Watch('onPropChange') avoidThumb: boolean = true;
  @Prop @Watch('onPropChange') compactLine: boolean = false;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private drawW: number = 0;
  private drawH: number = 0;
  private lastW: number = -1;
  private lastH: number = -1;
  private lastThumbX: number = -999;
  private lastTrackThickness: number = -1;
  private lastThumbRadius: number = -1;
  private lastAvoidThumb: boolean = true;
  private lastCompactLine: boolean = false;
  private lastSig: string = '';

  private onPropChange(): void {
    this.redraw(false);
  }

  private drawCapsuleRect(
    x: number,
    y: number,
    w: number,
    h: number,
    radius: number,
    roundLeft: boolean,
    roundRight: boolean
  ): void {
    const maxR: number = Math.min(radius, w * 0.5, h * 0.5);
    const rL: number = roundLeft ? maxR : 0;
    const rR: number = roundRight ? maxR : 0;
    this.ctx.beginPath();
    this.ctx.moveTo(x + rL, y);
    this.ctx.lineTo(x + w - rR, y);
    if (rR > 0) {
      this.ctx.quadraticCurveTo(x + w, y, x + w, y + rR);
      this.ctx.lineTo(x + w, y + h - rR);
      this.ctx.quadraticCurveTo(x + w, y + h, x + w - rR, y + h);
    } else {
      this.ctx.lineTo(x + w, y + h);
    }
    this.ctx.lineTo(x + rL, y + h);
    if (rL > 0) {
      this.ctx.quadraticCurveTo(x, y + h, x, y + h - rL);
      this.ctx.lineTo(x, y + rL);
      this.ctx.quadraticCurveTo(x, y, x + rL, y);
    } else {
      this.ctx.lineTo(x, y);
    }
    this.ctx.closePath();
  }

  private redraw(force: boolean = false): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width > 0 ? this.ctx.width : this.drawW;
    const h: number = this.ctx.height > 0 ? this.ctx.height : this.drawH;
    if (w <= 4 || h <= 1) {
      return;
    }
    const clampedRatio: number = Math.max(0, Math.min(1, Number.isFinite(this.progressRatio) ? this.progressRatio : 0));
    const thumbX: number = w * clampedRatio;
    const sig: string = sponsorBarSegmentsSignature(this.segments);
    const effectiveAvoid: boolean = this.avoidThumb && !this.compactLine;
    const sameGeom: boolean = sig === this.lastSig &&
      Math.abs(this.lastW - w) < 0.5 &&
      Math.abs(this.lastH - h) < 0.5 &&
      Math.abs(this.lastTrackThickness - this.trackThickness) < 0.1 &&
      Math.abs(this.lastThumbRadius - this.thumbRadius) < 0.1 &&
      this.lastAvoidThumb === effectiveAvoid &&
      this.lastCompactLine === this.compactLine;
    if (!force && sameGeom && (!effectiveAvoid || Math.abs(thumbX - this.lastThumbX) < 0.8)) {
      return;
    }
    this.lastSig = sig;
    this.lastW = w;
    this.lastH = h;
    this.lastThumbX = thumbX;
    this.lastTrackThickness = this.trackThickness;
    this.lastThumbRadius = this.thumbRadius;
    this.lastAvoidThumb = effectiveAvoid;
    this.lastCompactLine = this.compactLine;

    this.ctx.clearRect(0, 0, w, h);
    if (this.segments.length === 0) {
      return;
    }

    if (this.compactLine) {
      const spans: SponsorBarPixelSpan[] = buildSponsorCanvasSpans(this.segments, w, 0, 0, 3.0);
      for (let i = 0; i < spans.length; i++) {
        const sp: SponsorBarPixelSpan = spans[i];
        this.ctx.fillStyle = sp.color;
        this.ctx.fillRect(sp.x, 0, sp.w, h);
      }
      return;
    }

    const barH: number = Math.max(2.8, Math.min(h - 2, this.trackThickness + 0.8));
    const midY: number = h * 0.5;
    const barTop: number = midY - barH * 0.5;
    const avoidR: number = effectiveAvoid ? Math.max(4, this.thumbRadius + 1.2) : 0;
    const spans: SponsorBarPixelSpan[] = buildSponsorCanvasSpans(this.segments, w, thumbX, avoidR, 4.0);
    if (spans.length === 0) {
      return;
    }

    for (let i = 0; i < spans.length; i++) {
      const sp: SponsorBarPixelSpan = spans[i];
      const padH: number = 0.7;
      const padLeft: number = sp.roundLeft ? 0.6 : 0;
      const padRight: number = sp.roundRight ? 0.6 : 0;
      const bgX: number = Math.max(0, sp.x - padLeft);
      const bgW: number = Math.min(w - bgX, sp.w + padLeft + padRight);
      const bgH: number = Math.min(h, barH + padH * 2);
      const bgTop: number = midY - bgH * 0.5;
      this.drawCapsuleRect(bgX, bgTop, bgW, bgH, bgH * 0.5, sp.roundLeft, sp.roundRight);
      this.ctx.fillStyle = 'rgba(0, 0, 0, 0.55)';
      this.ctx.fill();

      this.drawCapsuleRect(sp.x, barTop, sp.w, barH, barH * 0.5, sp.roundLeft, sp.roundRight);
      this.ctx.fillStyle = sp.color;
      this.ctx.fill();
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
      .onReady(() => {
        this.ready = true;
        this.redraw(true);
      })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const nw: number = Number(newArea.width);
        const nh: number = Number(newArea.height);
        let changed: boolean = false;
        if (Number.isFinite(nw) && nw > 0 && Math.abs(nw - this.drawW) >= 0.5) {
          this.drawW = nw;
          changed = true;
        }
        if (Number.isFinite(nh) && nh > 0 && Math.abs(nh - this.drawH) >= 0.5) {
          this.drawH = nh;
          changed = true;
        }
        if (this.ready && changed) {
          this.redraw(true);
        }
      })
  }
}
