import displaySync from '@ohos.graphics.displaySync';
import { DanmakuItem } from '../../common/Types';

interface ActiveDanmaku {
  item: DanmakuItem;
  displayText: string;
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
 * 原生高帧率弹幕渲染层（CanvasRenderingContext2D + DisplaySync 锁屏刷新率，全面对齐 PiliPlus）：
 * - 支持滚动、顶部、底部三种核心弹幕模式；
 * - 支持实时屏蔽类型（滚动 / 顶部 / 底部 / 彩色）、屏蔽关键词与 6 秒内重复弹幕合并（×N）；
 * - 运动学防追尾轨道调度 + 细黑描边，任何亮暗视频画面都清晰易读。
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
  @Prop blockScroll: boolean = false;
  @Prop blockTop: boolean = false;
  @Prop blockBottom: boolean = false;
  @Prop blockColor: boolean = false;
  @Prop mergeDup: boolean = true;
  @Prop blockedWords: string[] = [];

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private sync: displaySync.DisplaySync | null = null;
  private canvasW: number = 0;
  private canvasH: number = 0;
  private active: ActiveDanmaku[] = [];
  private recentTexts: Map<string, number> = new Map<string, number>();
  private recentCounts: Map<string, number> = new Map<string, number>();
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
    this.recentTexts.clear();
    this.recentCounts.clear();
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
    this.recentTexts.clear();
    this.recentCounts.clear();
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

  private isBlocked(item: DanmakuItem): boolean {
    if (item.mode === 4 && this.blockBottom) {
      return true;
    }
    if (item.mode === 5 && this.blockTop) {
      return true;
    }
    if (item.mode !== 4 && item.mode !== 5 && this.blockScroll) {
      return true;
    }
    if (this.blockColor) {
      const hex: string = item.colorHex.toUpperCase();
      if (hex !== '#FFFFFF' && hex !== '#FFFFFFFF') {
        return true;
      }
    }
    if (this.blockedWords.length > 0) {
      const low: string = item.content.toLowerCase();
      for (let i = 0; i < this.blockedWords.length; i++) {
        const kw: string = this.blockedWords[i].trim().toLowerCase();
        if (kw !== '' && low.indexOf(kw) >= 0) {
          return true;
        }
      }
    }
    return false;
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

    if (Math.abs(this.currentMs - this.lastVideoMs) > 2500) {
      this.active = [];
      this.recentTexts.clear();
      this.recentCounts.clear();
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
    const baseFont: number = Math.round(16 * Math.max(0.7, Math.min(1.6, this.fontScale)));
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
      if (this.isBlocked(item)) {
        continue;
      }

      // 6 秒内重复弹幕合并：已有在屏相同文案则直接叠加 ×N 计数，拒绝满屏刷屏遮挡
      const normKey: string = item.content.trim().toLowerCase();
      if (this.mergeDup && normKey !== '') {
        const lastAt: number | undefined = this.recentTexts.get(normKey);
        if (lastAt !== undefined && Math.abs(this.currentMs - lastAt) < 6000) {
          const prevCnt: number = this.recentCounts.get(normKey) ?? 1;
          const nextCnt: number = prevCnt + 1;
          this.recentCounts.set(normKey, nextCnt);
          this.recentTexts.set(normKey, this.currentMs);
          for (let j = this.active.length - 1; j >= 0; j--) {
            if (this.active[j].item.content.trim().toLowerCase() === normKey) {
              this.active[j].displayText = this.active[j].item.content + ' x' + nextCnt;
              break;
            }
          }
          continue;
        }
        this.recentTexts.set(normKey, this.currentMs);
        this.recentCounts.set(normKey, 1);
        if (this.recentTexts.size > 160) {
          this.recentTexts.clear();
          this.recentCounts.clear();
        }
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
          displayText: item.content,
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
        const speed: number = (this.canvasW + measuredW) / (6.8 / Math.max(0.5, this.speedScale)) *
          Math.max(0.5, this.playbackSpeed);
        const lane: number = this.pickScrollLane(maxLanes, speed);
        if (lane < 0) {
          continue;
        }
        this.active.push({
          item: item,
          displayText: item.content,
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
    this.ctx.globalAlpha = Math.max(0.15, Math.min(1.0, this.opacityLevel));
    this.ctx.lineWidth = 2.4;
    this.ctx.strokeStyle = 'rgba(0,0,0,0.78)';
    this.ctx.lineJoin = 'round';

    const survivors: ActiveDanmaku[] = [];
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (a.speedPxPerSec > 0) {
        a.x -= a.speedPxPerSec * dtSec;
        if (a.x + a.width < -24) {
          continue;
        }
      } else {
        if (this.currentMs - a.spawnedAtMs > a.durationMs) {
          continue;
        }
      }
      this.ctx.font = 'bold ' + a.fontPx + 'vp sans-serif';
      this.ctx.strokeText(a.displayText, a.x, a.y);
      this.ctx.fillStyle = a.item.colorHex;
      this.ctx.fillText(a.displayText, a.x, a.y);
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
