import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';

function sameNumberArrayContent(a: number[], b: number[]): boolean {
  if (a === b) {
    return true;
  }
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) {
      return false;
    }
  }
  return true;
}

/** B 站同款平滑高能曲线 Canvas：紧贴进度条轨道上方绘制连续渐变波峰，并按精确播放比例无级分色 */
@Component
export struct HighEnergyWaveView {
  @Prop @Watch('onPropChange') samples: number[] = [];
  @Prop @Watch('onPropChange') progressRatio: number = 0;
  @Prop @Watch('onPropChange') accentColor: string = '#FB7299';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private drawW: number = 0;
  private drawH: number = 0;
  private cachedW: number = -1;
  private cachedH: number = -1;
  private cachedSamplesRef: number[] = [];
  private cachedXs: number[] = [];
  private cachedYs: number[] = [];
  private lastSplitX: number = -999;
  private lastAccent: string = '';

  private onPropChange(): void {
    this.redraw(false);
  }

  private ensureCurvePoints(w: number, baseY: number, maxAmp: number, minAmp: number): boolean {
    const pts: number[] = this.samples;
    const n: number = pts.length;
    if (n < 2) {
      return false;
    }
    if (sameNumberArrayContent(this.cachedSamplesRef, pts) && Math.abs(this.cachedW - w) < 0.5 && Math.abs(this.cachedH - baseY) < 0.5 &&
      this.cachedXs.length === n) {
      return true;
    }
    const stepX: number = w / (n - 1);
    const xs: number[] = [];
    const ys: number[] = [];
    for (let i = 0; i < n; i++) {
      const v: number = Number.isFinite(pts[i]) ? Math.max(0, Math.min(1, pts[i])) : 0;
      const amp: number = minAmp + v * (maxAmp - minAmp);
      xs.push(i * stepX);
      ys.push(Math.max(1.2, baseY - amp));
    }
    this.cachedSamplesRef = pts.slice();
    this.cachedW = w;
    this.cachedH = baseY;
    this.cachedXs = xs;
    this.cachedYs = ys;
    return true;
  }

  private buildCurvePath(w: number, baseY: number, maxAmp: number, minAmp: number): void {
    if (!this.ensureCurvePoints(w, baseY, maxAmp, minAmp)) {
      return;
    }
    const xs: number[] = this.cachedXs;
    const ys: number[] = this.cachedYs;
    const n: number = xs.length;
    this.ctx.beginPath();
    this.ctx.moveTo(0, baseY);
    this.ctx.lineTo(xs[0], ys[0]);
    for (let i = 1; i < n - 1; i++) {
      const midX: number = (xs[i] + xs[i + 1]) * 0.5;
      const midY: number = (ys[i] + ys[i + 1]) * 0.5;
      this.ctx.quadraticCurveTo(xs[i], ys[i], midX, midY);
    }
    this.ctx.lineTo(xs[n - 1], ys[n - 1]);
    this.ctx.lineTo(w, baseY);
    this.ctx.closePath();
  }

  private buildTopStrokePath(w: number, baseY: number, maxAmp: number, minAmp: number): void {
    if (!this.ensureCurvePoints(w, baseY, maxAmp, minAmp)) {
      return;
    }
    const xs: number[] = this.cachedXs;
    const ys: number[] = this.cachedYs;
    const n: number = xs.length;
    this.ctx.beginPath();
    this.ctx.moveTo(xs[0], ys[0]);
    for (let i = 1; i < n - 1; i++) {
      const midX: number = (xs[i] + xs[i + 1]) * 0.5;
      const midY: number = (ys[i] + ys[i + 1]) * 0.5;
      this.ctx.quadraticCurveTo(xs[i], ys[i], midX, midY);
    }
    this.ctx.lineTo(xs[n - 1], ys[n - 1]);
  }

  private redraw(force: boolean = false): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width > 0 ? this.ctx.width : this.drawW;
    const h: number = this.ctx.height > 0 ? this.ctx.height : this.drawH;
    if (w <= 4 || h <= 4) {
      return;
    }
    const baseY: number = h - 0.5;
    const ratio: number = Math.max(0, Math.min(1, Number.isFinite(this.progressRatio) ? this.progressRatio : 0));
    const splitX: number = w * ratio;
    const geomSame: boolean = sameNumberArrayContent(this.cachedSamplesRef, this.samples) &&
      Math.abs(this.cachedW - w) < 0.5 &&
      Math.abs(this.cachedH - baseY) < 0.5 &&
      this.lastAccent === this.accentColor;
    if (!force && geomSame && Math.abs(splitX - this.lastSplitX) < 0.8) {
      return;
    }
    this.lastSplitX = splitX;
    this.lastAccent = this.accentColor;
    this.ctx.clearRect(0, 0, w, h);
    if (this.samples.length < 2) {
      return;
    }
    const maxAmp: number = Math.max(6, h - 2.5);
    const minAmp: number = 1.6;

    if (splitX < w) {
      this.ctx.save();
      this.ctx.beginPath();
      this.ctx.rect(splitX, 0, w - splitX, h);
      this.ctx.clip();
      const unplayedGrad: CanvasGradient = this.ctx.createLinearGradient(0, 0, 0, baseY);
      unplayedGrad.addColorStop(0.0, 'rgba(255, 255, 255, 0.46)');
      unplayedGrad.addColorStop(1.0, 'rgba(255, 255, 255, 0.10)');
      this.buildCurvePath(w, baseY, maxAmp, minAmp);
      this.ctx.fillStyle = unplayedGrad;
      this.ctx.fill();
      this.buildTopStrokePath(w, baseY, maxAmp, minAmp);
      this.ctx.strokeStyle = 'rgba(255, 255, 255, 0.72)';
      this.ctx.lineWidth = 1.1;
      this.ctx.stroke();
      this.ctx.restore();
    }

    if (splitX > 0.5) {
      this.ctx.save();
      this.ctx.beginPath();
      this.ctx.rect(0, 0, splitX, h);
      this.ctx.clip();
      const playedGrad: CanvasGradient = this.ctx.createLinearGradient(0, 0, 0, baseY);
      playedGrad.addColorStop(0.0, this.hexToRgba(this.accentColor, 0.68));
      playedGrad.addColorStop(1.0, this.hexToRgba(this.accentColor, 0.16));
      this.buildCurvePath(w, baseY, maxAmp, minAmp);
      this.ctx.fillStyle = playedGrad;
      this.ctx.fill();
      this.buildTopStrokePath(w, baseY, maxAmp, minAmp);
      this.ctx.strokeStyle = this.accentColor;
      this.ctx.lineWidth = 1.4;
      this.ctx.stroke();
      this.ctx.restore();
    }
  }

  private hexToRgba(hex: string, alpha: number): string {
    const clean: string = hex.replace('#', '').trim();
    const rgbHex: string = clean.length === 8 ? clean.substring(2) : clean;
    if (rgbHex.length === 6) {
      const r: number = parseInt(rgbHex.substring(0, 2), 16);
      const g: number = parseInt(rgbHex.substring(2, 4), 16);
      const b: number = parseInt(rgbHex.substring(4, 6), 16);
      if (Number.isFinite(r) && Number.isFinite(g) && Number.isFinite(b)) {
        return 'rgba(' + r + ', ' + g + ', ' + b + ', ' + alpha.toFixed(2) + ')';
      }
    }
    return 'rgba(251, 114, 153, ' + alpha.toFixed(2) + ')';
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

/** 进度条章节分段节点刻度层：与 Slider 轨道严格对齐，绘制高对比度分段刻度标记（零触控拦截） */
@Component
export struct ChapterTrackMarkersView {
  @Prop @Watch('onPropChange') markerRatios: number[] = [];
  @Prop @Watch('onPropChange') progressRatio: number = 0;
  @Prop @Watch('onPropChange') activeChapterRatio: number = -1;
  @Prop @Watch('onPropChange') accentColor: string = '#FB7299';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private drawW: number = 0;
  private drawH: number = 0;
  private lastW: number = -1;
  private lastH: number = -1;
  private lastThumbX: number = -999;
  private lastActiveRatio: number = -999;
  private lastMarkersRef: number[] = [];

  private onPropChange(): void {
    this.redraw(false);
  }

  private drawRoundRect(x: number, y: number, w: number, h: number, r: number): void {
    const rad: number = Math.min(r, w * 0.5, h * 0.5);
    this.ctx.beginPath();
    this.ctx.moveTo(x + rad, y);
    this.ctx.lineTo(x + w - rad, y);
    this.ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
    this.ctx.lineTo(x + w, y + h - rad);
    this.ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
    this.ctx.lineTo(x + rad, y + h);
    this.ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
    this.ctx.lineTo(x, y + rad);
    this.ctx.quadraticCurveTo(x, y, x + rad, y);
    this.ctx.closePath();
  }

  private redraw(force: boolean = false): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width > 0 ? this.ctx.width : this.drawW;
    const h: number = this.ctx.height > 0 ? this.ctx.height : this.drawH;
    if (w <= 8 || h <= 4) {
      return;
    }
    const thumbX: number = w * Math.max(0, Math.min(1, Number.isFinite(this.progressRatio) ? this.progressRatio : 0));
    const sameState: boolean = sameNumberArrayContent(this.lastMarkersRef, this.markerRatios) &&
      Math.abs(this.lastW - w) < 0.5 &&
      Math.abs(this.lastH - h) < 0.5 &&
      Math.abs(this.lastActiveRatio - this.activeChapterRatio) < 0.001;
    if (!force && sameState && Math.abs(thumbX - this.lastThumbX) < 1.0) {
      return;
    }
    this.lastMarkersRef = this.markerRatios.slice();
    this.lastW = w;
    this.lastH = h;
    this.lastThumbX = thumbX;
    this.lastActiveRatio = this.activeChapterRatio;
    this.ctx.clearRect(0, 0, w, h);
    if (this.markerRatios.length === 0) {
      return;
    }
    const midY: number = h * 0.5;
    for (let i = 0; i < this.markerRatios.length; i++) {
      const r: number = this.markerRatios[i];
      if (!Number.isFinite(r) || r <= 0.005 || r >= 0.995) {
        continue;
      }
      const x: number = w * r;
      if (Math.abs(x - thumbX) < 6.5) {
        continue;
      }
      const isCurrentEdge: boolean = this.activeChapterRatio > 0 && Math.abs(r - this.activeChapterRatio) < 0.002;
      const tickW: number = isCurrentEdge ? 2.6 : 2.0;
      const tickH: number = isCurrentEdge ? 8.0 : 6.2;
      this.drawRoundRect(x - (tickW + 1.4) * 0.5, midY - (tickH + 1.4) * 0.5, tickW + 1.4, tickH + 1.4, 1.4);
      this.ctx.fillStyle = 'rgba(0, 0, 0, 0.72)';
      this.ctx.fill();
      this.drawRoundRect(x - tickW * 0.5, midY - tickH * 0.5, tickW, tickH, 1.0);
      this.ctx.fillStyle = isCurrentEdge ? '#FFFFFF' : (r <= this.progressRatio ? '#FFF5F8' : 'rgba(255, 255, 255, 0.92)');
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

/** 播放工具箱快捷功能磁贴（独立 @Component + @Prop 确保 @State 切换时高亮状态实时刷新） */
@Component
export struct PlayerMoreToolTile {
  sym: Resource = $r('sys.symbol.gearshape');
  @Prop label: string = '';
  @Prop active: boolean = false;
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 5 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.sym)
          .fontSize(20)
          .fontColor([this.active ? this.pal.accentInk : this.pal.fg])
      }
      .width(42)
      .height(42)
      .borderRadius(21)
      .backgroundColor(this.active ? this.pal.accent : this.pal.surface2)
      Text(this.label)
        .fontSize(11)
        .fontWeight(this.active ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.active ? this.pal.accent : this.pal.fg)
        .maxLines(1)
    }
    .width('25%')
    .margin({ bottom: 10 })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.onTap();
    })
  }
}

/** 系统投播入口展示卡片（供 AVCastPicker customPicker 及占位态复用） */
@Component
export struct SystemCastPickerCardView {
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.TV_tv'))
          .fontSize(18)
          .fontColor([this.pal.accent])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(this.pal.accentSoft)

      Column({ space: 2 }) {
        Text('系统投播（Cast+ / 智慧屏 / DLNA）')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('系统 Cast+ / 智慧屏通用投播（不含 B 站弹幕）')
          .fontSize(11)
          .fontColor(this.pal.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([this.pal.dim2])
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.pal.surface2)
    .alignItems(VerticalAlign.Center)
  }
}
