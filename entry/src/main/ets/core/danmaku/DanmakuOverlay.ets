import displaySync from '@ohos.graphics.displaySync';
import { DanmakuItem } from '../../common/Types';
import { matchAnyPattern } from '../filter/HomeFilterEngine';

interface ActiveDanmaku {
  item: DanmakuItem;
  normKey: string;
  displayText: string;
  mergeCount: number;
  lane: number;
  x: number;
  y: number;
  width: number;
  speedPxPerSec: number;
  spawnedAtMs: number;
  durationMs: number;
  baseFontPx: number;
  fontPx: number;
}

/** 供 PlayerPage 在点击画面时命中屏幕上正在飘过的弹幕，并支持直播弹幕实时直推（对齐 PiliNara） */
export class DanmakuHitBridge {
  hitTest: (x: number, y: number) => DanmakuItem | null = () => null;
  pushLive: (item: DanmakuItem) => void = () => {};
  clearLive: () => void = () => {};
}

/** Pakku 风格弹幕聚类归一化：折叠重复标点、空格与长串 2333 / 哈哈哈哈 */
function normalizePakkuKey(raw: string): string {
  let s: string = raw.trim().toLowerCase();
  if (s === '') {
    return '';
  }
  s = s.replace(/[\s!！?？~～.。,，、·…]+/g, '');
  s = s.replace(/哈{2,}/g, '哈哈');
  s = s.replace(/23{2,}/g, '233');
  s = s.replace(/6{3,}/g, '666');
  s = s.replace(/w{3,}/g, 'www');
  return s;
}

/**
 * 原生高帧率弹幕渲染层（CanvasRenderingContext2D + DisplaySync 锁屏刷新率，全面对齐 PiliNara）：
 * - 支持滚动、顶部、底部三种核心弹幕模式；
 * - 支持屏蔽类型（滚动 / 顶部 / 底部 / 彩色）、正则表达式屏蔽词、屏蔽发送者 midHash；
 * - 支持 Pakku 风格相似弹幕合并（×N）并按重复次数平滑放大字号（阈值/增长率可调）；
 * - 支持通过 DanmakuHitBridge 像素级命中点选屏幕上的弹幕进行复制/屏蔽。
 */
@Component
export struct DanmakuOverlay {
  @Prop items: DanmakuItem[] = [];
  @Prop isLive: boolean = false;
  @Prop @Watch('onPlayingChange') isPlaying: boolean = false;
  @Prop @Watch('onEnabledChange') dmEnabled: boolean = true;
  @Prop @Watch('onSeekRevision') seekRevision: number = 0;
  @Prop currentMs: number = 0;
  @Prop playbackSpeed: number = 1.0;
  @Prop opacityLevel: number = 0.85;
  @Prop fontScale: number = 1.0;
  @Prop displayArea: number = 0.5;
  @Prop speedScale: number = 1.0;
  @Prop lineHeightScale: number = 1.5;
  @Prop blockScroll: boolean = false;
  @Prop blockTop: boolean = false;
  @Prop blockBottom: boolean = false;
  @Prop blockColor: boolean = false;
  @Prop mergeDup: boolean = true;
  @Prop mergeScaleOn: boolean = true;
  @Prop mergeThreshold: number = 2;
  @Prop mergeRate: number = 0.15;
  @Prop blockedWords: string[] = [];
  @Prop blockedHashes: string[] = [];
  hitBridge: DanmakuHitBridge | null = null;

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
  private liveClockMs: number = 0;
  private pendingLive: DanmakuItem[] = [];
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    if (this.hitBridge !== null) {
      this.hitBridge.hitTest = (tapX: number, tapY: number): DanmakuItem | null => {
        return this.findDanmakuAt(tapX, tapY);
      };
      this.hitBridge.pushLive = (item: DanmakuItem): void => {
        if (!this.mounted || !this.dmEnabled) {
          return;
        }
        this.pendingLive.push(item);
        if (this.pendingLive.length > 80) {
          this.pendingLive.splice(0, this.pendingLive.length - 80);
        }
      };
      this.hitBridge.clearLive = (): void => {
        this.pendingLive = [];
        this.active = [];
        this.recentTexts.clear();
        this.recentCounts.clear();
        this.liveClockMs = 0;
        this.clearCanvas();
      };
    }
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
    if (this.hitBridge !== null) {
      this.hitBridge.hitTest = () => null;
      this.hitBridge.pushLive = () => {};
      this.hitBridge.clearLive = () => {};
    }
    if (this.sync !== null) {
      try {
        this.sync.stop();
        this.sync.off('frame');
      } catch (_e) {
      }
      this.sync = null;
    }
    this.active = [];
    this.pendingLive = [];
    this.recentTexts.clear();
    this.recentCounts.clear();
  }

  private findDanmakuAt(tapX: number, tapY: number): DanmakuItem | null {
    if (!this.dmEnabled || this.active.length === 0) {
      return null;
    }
    for (let i = this.active.length - 1; i >= 0; i--) {
      const a: ActiveDanmaku = this.active[i];
      const topY: number = a.y - a.fontPx - 6;
      const botY: number = a.y + 8;
      if (tapX >= a.x - 8 && tapX <= a.x + a.width + 12 && tapY >= topY && tapY <= botY) {
        return a.item;
      }
    }
    return null;
  }

  private onPlayingChange(): void {
    this.updateLoopState();
  }

  private onEnabledChange(): void {
    if (!this.dmEnabled) {
      this.active = [];
      this.pendingLive = [];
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
    if (this.blockedHashes.length > 0 && item.senderHash !== undefined && item.senderHash !== '') {
      if (this.blockedHashes.indexOf(item.senderHash) >= 0) {
        return true;
      }
    }
    if (this.blockedWords.length > 0 && matchAnyPattern(item.content, this.blockedWords)) {
      return true;
    }
    return false;
  }

  private computeScaledFontPx(baseFontPx: number, count: number): number {
    if (!this.mergeScaleOn || count < Math.max(2, this.mergeThreshold)) {
      return baseFontPx;
    }
    const extra: number = count - Math.max(2, this.mergeThreshold) + 1;
    const rate: number = Math.max(0.05, Math.min(0.6, this.mergeRate));
    const scale: number = Math.min(1.7, 1 + Math.log2(extra + 1) * rate);
    return Math.round(baseFontPx * scale);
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

    if (this.isLive) {
      this.liveClockMs += dtSec * 1000;
      this.spawnPendingLive(this.liveClockMs);
      this.stepAndRender(dtSec, this.liveClockMs);
      return;
    }

    if (Math.abs(this.currentMs - this.lastVideoMs) > 2500) {
      this.active = [];
      this.recentTexts.clear();
      this.recentCounts.clear();
      this.cursorIdx = this.findStartIndex(this.currentMs);
    }
    this.lastVideoMs = this.currentMs;

    this.spawnDueDanmakus();
    this.stepAndRender(dtSec, this.currentMs);
  }

  private spawnPendingLive(nowMs: number): void {
    if (this.pendingLive.length === 0) {
      return;
    }
    const baseFont: number = Math.round(16 * Math.max(0.7, Math.min(1.6, this.fontScale)));
    const lhScale: number = Math.max(1.1, Math.min(2.4, this.lineHeightScale));
    const lineHeight: number = Math.round(baseFont * lhScale);
    const areaRatio: number = Math.max(0.25, Math.min(1.0, this.displayArea));
    const maxLanes: number = Math.max(2, Math.floor((this.canvasH * areaRatio - 10) / lineHeight));

    let spawnedThisFrame: number = 0;
    while (this.pendingLive.length > 0 && spawnedThisFrame < 6) {
      const item: DanmakuItem | undefined = this.pendingLive.shift();
      if (item === undefined) {
        break;
      }
      if (this.spawnSingleDanmaku(item, nowMs, baseFont, lineHeight, maxLanes)) {
        spawnedThisFrame++;
      }
    }
  }

  private spawnDueDanmakus(): void {
    if (this.items.length === 0) {
      return;
    }
    const baseFont: number = Math.round(16 * Math.max(0.7, Math.min(1.6, this.fontScale)));
    const lhScale: number = Math.max(1.1, Math.min(2.4, this.lineHeightScale));
    const lineHeight: number = Math.round(baseFont * lhScale);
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
      if (this.spawnSingleDanmaku(item, this.currentMs, baseFont, lineHeight, maxLanes)) {
        spawnedThisFrame++;
      }
    }
  }

  private spawnSingleDanmaku(
    item: DanmakuItem,
    nowMs: number,
    baseFont: number,
    lineHeight: number,
    maxLanes: number
  ): boolean {
    if (this.isBlocked(item)) {
      return false;
    }

    // Pakku 风格 6 秒滑窗相似弹幕合并 + 重复次数字号平滑缩放
    const normKey: string = normalizePakkuKey(item.content);
    if (this.mergeDup && normKey !== '') {
      const lastAt: number | undefined = this.recentTexts.get(normKey);
      if (lastAt !== undefined && Math.abs(nowMs - lastAt) < 6000) {
        const prevCnt: number = this.recentCounts.get(normKey) ?? 1;
        const nextCnt: number = prevCnt + 1;
        this.recentCounts.set(normKey, nextCnt);
        this.recentTexts.set(normKey, nowMs);
        for (let j = this.active.length - 1; j >= 0; j--) {
          if (this.active[j].normKey === normKey) {
            this.active[j].mergeCount = nextCnt;
            this.active[j].displayText = this.active[j].item.content + ' ×' + nextCnt;
            const nextFont: number = this.computeScaledFontPx(this.active[j].baseFontPx, nextCnt);
            if (nextFont !== this.active[j].fontPx) {
              this.active[j].fontPx = nextFont;
              this.ctx.font = 'bold ' + nextFont + 'vp sans-serif';
              this.active[j].width = Math.max(32, this.ctx.measureText(this.active[j].displayText).width + 10);
            }
            break;
          }
        }
        return false;
      }
      this.recentTexts.set(normKey, nowMs);
      this.recentCounts.set(normKey, 1);
      if (this.recentTexts.size > 180) {
        this.recentTexts.clear();
        this.recentCounts.clear();
      }
    }

    if (this.active.length >= 60) {
      return false;
    }

    const fontPx: number = item.fontSize <= 18 ? Math.max(12, baseFont - 2) : baseFont;
    this.ctx.font = 'bold ' + fontPx + 'vp sans-serif';
    const measuredW: number = Math.max(32, this.ctx.measureText(item.content).width + 8);

    if (item.mode === 4 || item.mode === 5) {
      const lane: number = this.pickFixedLane(item.mode, maxLanes);
      if (lane < 0) {
        return false;
      }
      const y: number = item.mode === 5
        ? (12 + (lane + 1) * lineHeight)
        : (this.canvasH - 16 - lane * lineHeight);
      this.active.push({
        item: item,
        normKey: normKey,
        displayText: item.content,
        mergeCount: 1,
        lane: lane,
        x: Math.max(8, (this.canvasW - measuredW) * 0.5),
        y: y,
        width: measuredW,
        speedPxPerSec: 0,
        spawnedAtMs: nowMs,
        durationMs: 3600,
        baseFontPx: fontPx,
        fontPx: fontPx
      });
      return true;
    }
    const speedFactor: number = this.isLive ? 1.0 : Math.max(0.5, this.playbackSpeed);
    const speed: number = (this.canvasW + measuredW) / (6.8 / Math.max(0.5, this.speedScale)) * speedFactor;
    const lane: number = this.pickScrollLane(maxLanes, speed);
    if (lane < 0) {
      return false;
    }
    this.active.push({
      item: item,
      normKey: normKey,
      displayText: item.content,
      mergeCount: 1,
      lane: lane,
      x: this.canvasW + 8,
      y: 12 + (lane + 1) * lineHeight,
      width: measuredW,
      speedPxPerSec: speed,
      spawnedAtMs: nowMs,
      durationMs: 9000,
      baseFontPx: fontPx,
      fontPx: fontPx
    });
    return true;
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

  private stepAndRender(dtSec: number, clockMs: number): void {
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
        if (clockMs - a.spawnedAtMs > a.durationMs) {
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
