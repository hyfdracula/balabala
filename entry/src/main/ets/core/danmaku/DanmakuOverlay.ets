import displaySync from '@ohos.graphics.displaySync';
import { DanmakuItem } from '../../common/Types';

interface ActiveDanmaku {
  item: DanmakuItem;
  lane: number;
  x: number;
  y: number;
  width: number;
  speedPxPerSec: number;
  spawnedAtMs: number;
  durationMs: number;
  fontPx: number;
}

/**
 * 原生高帧率弹幕渲染层（CanvasRenderingContext2D + DisplaySync 锁屏刷新率）：
 * - 支持滚动、顶部、底部三种核心弹幕模式；
 * - 碰撞防重叠轨道调度 + 细黑描边，任何亮暗视频画面都清晰易读；
 * - 自动跟随播放进度、倍速、暂停、拖拽 Seek 与弹幕设置（开关/透明度/字号/显示区域/速度）。
 */
@Component
export struct DanmakuOverlay {
  @Prop items: DanmakuItem[] = [];
  @Prop @Watch('onPlayingChange') isPlaying: boolean = false;
  @Prop @Watch('onEnabledChange') dmEnabled: boolean = true;
  @Prop @Watch('onSeekRevision') seekRevision: number = 0;
  @Prop currentMs: number = 0;
  @Prop playbackSpeed: number = 1.0;
  @Prop opacityLevel: number = 0.85;
  @Prop fontScale: number = 1.0;
  @Prop displayArea: number = 0.5;
  @Prop speedScale: number = 1.0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private sync: displaySync.DisplaySync | null = null;
  private canvasW: number = 0;
  private canvasH: number = 0;
  private active: ActiveDanmaku[] = [];
  private cursorIdx: number = 0;
  private lastFrameNs: number = 0;
  private lastVideoMs: number = 0;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.sync = displaySync.create();
    try {
      this.sync.setExpectedFrameRateRange({ expected: 60, min: 30, max: 120 });
    } catch (_e) {
    }
    this.sync.on('frame', (info: displaySync.IntervalInfo) => {
      this.onFrame(info.timestamp);
    });
    if (this.isPlaying && this.dmEnabled) {
      this.sync.start();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    if (this.sync !== null) {
      try {
        this.sync.stop();
        this.sync.off('frame');
      } catch (_e) {
      }
      this.sync = null;
    }
    this.active = [];
  }

  private onPlayingChange(): void {
    this.updateLoopState();
  }

  private onEnabledChange(): void {
    if (!this.dmEnabled) {
      this.active = [];
      this.clearCanvas();
    }
    this.updateLoopState();
  }

  private onSeekRevision(): void {
    this.active = [];
    this.cursorIdx = this.findStartIndex(this.currentMs);
    this.lastVideoMs = this.currentMs;
    this.clearCanvas();
  }

  private updateLoopState(): void {
    if (this.sync === null || !this.mounted) {
      return;
    }
    if (this.isPlaying && this.dmEnabled) {
      this.lastFrameNs = 0;
      this.sync.start();
    } else {
      this.sync.stop();
    }
  }

  private findStartIndex(targetMs: number): number {
    let lo: number = 0;
    let hi: number = this.items.length;
    while (lo < hi) {
      const mid: number = (lo + hi) >>> 1;
      if (this.items[mid].progressMs < targetMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  private clearCanvas(): void {
    if (this.canvasW > 0 && this.canvasH > 0) {
      this.ctx.clearRect(0, 0, this.canvasW, this.canvasH);
    }
  }

  private onFrame(timestampNs: number): void {
    if (!this.dmEnabled || !this.isPlaying || this.canvasW <= 0 || this.canvasH <= 0) {
      return;
    }
    let dtSec: number = 0.016;
    if (this.lastFrameNs > 0 && timestampNs > this.lastFrameNs) {
      dtSec = Math.min(0.05, (timestampNs - this.lastFrameNs) / 1000000000);
    }
    this.lastFrameNs = timestampNs;

    // 如果外部进度大幅跳变（超过 2.5s），重定位游标
    if (Math.abs(this.currentMs - this.lastVideoMs) > 2500) {
      this.active = [];
      this.cursorIdx = this.findStartIndex(this.currentMs);
    }
    this.lastVideoMs = this.currentMs;

    this.spawnDueDanmakus();
    this.stepAndRender(dtSec);
  }

  private spawnDueDanmakus(): void {
    if (this.items.length === 0) {
      return;
    }
    const baseFont: number = Math.round(16 * Math.max(0.75, Math.min(1.5, this.fontScale)));
    const lineHeight: number = Math.round(baseFont * 1.45);
    const areaRatio: number = Math.max(0.25, Math.min(1.0, this.displayArea));
    const maxLanes: number = Math.max(2, Math.floor((this.canvasH * areaRatio - 10) / lineHeight));

    let spawnedThisFrame: number = 0;
    while (this.cursorIdx < this.items.length && spawnedThisFrame < 6) {
      const item: DanmakuItem = this.items[this.cursorIdx];
      if (item.progressMs > this.currentMs + 120) {
        break;
      }
      this.cursorIdx++;
      if (this.currentMs - item.progressMs > 1200) {
        continue;
      }
      if (this.active.length >= 60) {
        continue;
      }

      const fontPx: number = item.fontSize <= 18 ? Math.max(12, baseFont - 2) : baseFont;
      this.ctx.font = 'bold ' + fontPx + 'vp sans-serif';
      const measuredW: number = Math.max(32, this.ctx.measureText(item.content).width + 8);

      if (item.mode === 4 || item.mode === 5) {
        const lane: number = this.pickFixedLane(item.mode, maxLanes);
        if (lane < 0) {
          continue;
        }
        const y: number = item.mode === 5
          ? (12 + (lane + 1) * lineHeight)
          : (this.canvasH - 16 - lane * lineHeight);
        this.active.push({
          item: item,
          lane: lane,
          x: Math.max(8, (this.canvasW - measuredW) * 0.5),
          y: y,
          width: measuredW,
          speedPxPerSec: 0,
          spawnedAtMs: this.currentMs,
          durationMs: 3600,
          fontPx: fontPx
        });
        spawnedThisFrame++;
      } else {
        const speed: number = (this.canvasW + measuredW) / (6.8 / Math.max(0.6, this.speedScale)) *
          Math.max(0.5, this.playbackSpeed);
        const lane: number = this.pickScrollLane(maxLanes, speed);
        if (lane < 0) {
          continue;
        }
        this.active.push({
          item: item,
          lane: lane,
          x: this.canvasW + 8,
          y: 12 + (lane + 1) * lineHeight,
          width: measuredW,
          speedPxPerSec: speed,
          spawnedAtMs: this.currentMs,
          durationMs: 9000,
          fontPx: fontPx
        });
        spawnedThisFrame++;
      }
    }
  }

  private pickScrollLane(maxLanes: number, speed: number): number {
    for (let lane = 0; lane < maxLanes; lane++) {
      let conflict: boolean = false;
      for (let i = 0; i < this.active.length; i++) {
        const a: ActiveDanmaku = this.active[i];
        if (a.speedPxPerSec <= 0 || a.lane !== lane) {
          continue;
        }
        const tailX: number = a.x + a.width + 28;
        if (tailX > this.canvasW) {
          conflict = true;
          break;
        }
        // 精确运动学防追尾：若后发弹幕更快，确保它在前车尾部完全离开左边界前绝不追上
        if (speed > a.speedPxPerSec) {
          const leadRemainSec: number = Math.max(0, (a.x + a.width) / a.speedPxPerSec);
          const catchUpDist: number = (speed - a.speedPxPerSec) * leadRemainSec;
          const initialGap: number = (this.canvasW + 8) - tailX;
          if (catchUpDist >= initialGap) {
            conflict = true;
            break;
          }
        }
      }
      if (!conflict) {
        return lane;
      }
    }
    return -1;
  }

  private pickFixedLane(mode: number, maxLanes: number): number {
    const cap: number = Math.min(maxLanes, 4);
    for (let lane = 0; lane < cap; lane++) {
      let occupied: boolean = false;
      for (let i = 0; i < this.active.length; i++) {
        const a: ActiveDanmaku = this.active[i];
        if (a.item.mode === mode && a.lane === lane) {
          occupied = true;
          break;
        }
      }
      if (!occupied) {
        return lane;
      }
    }
    return -1;
  }

  private stepAndRender(dtSec: number): void {
    this.ctx.clearRect(0, 0, this.canvasW, this.canvasH);
    this.ctx.globalAlpha = Math.max(0.2, Math.min(1.0, this.opacityLevel));
    this.ctx.lineWidth = 2.4;
    this.ctx.strokeStyle = 'rgba(0,0,0,0.78)';
    this.ctx.lineJoin = 'round';

    const survivors: ActiveDanmaku[] = [];
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (a.speedPxPerSec > 0) {
        a.x -= a.speedPxPerSec * dtSec;
        if (a.x + a.width < -16) {
          continue;
        }
      } else {
        if (this.currentMs - a.spawnedAtMs > a.durationMs) {
          continue;
        }
      }
      this.ctx.font = 'bold ' + a.fontPx + 'vp sans-serif';
      this.ctx.strokeText(a.item.content, a.x, a.y);
      this.ctx.fillStyle = a.item.colorHex;
      this.ctx.fillText(a.item.content, a.x, a.y);
      survivors.push(a);
    }
    this.active = survivors;
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        this.canvasW = Number(newVal.width);
        this.canvasH = Number(newVal.height);
      })
      .hitTestBehavior(HitTestMode.None)
  }
}
