import { display, UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import displaySync from '@ohos.graphics.displaySync';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import {
  DanmakuDirtyBand,
  resolveDanmakuDirtyBand,
  resolveDanmakuFrameTimestampNs
} from '../../common/FreeWindowPolicy';
import { SafeArea } from '../../common/SafeArea';
import { StorageKeys } from '../../common/StorageKeys';
import { DanmakuItem } from '../../common/Types';
import { matchAnyPattern } from '../filter/HomeFilterEngine';
import {
  computeLiveOverlayStickerSize,
  formatLiveOverlayDanmakuText,
  LiveStickerDisplaySize,
  LiveTextSegment,
  tokenizeLiveDanmakuText
} from '../live/LiveEmoteProtocol';
import { BiliHttp } from '../net/BiliHttp';
import { DANMAKU_FONT_DEFAULT, DanmakuFontManager } from './DanmakuFontManager';
import {
  computePickedDanmakuFixedElapsedMs,
  DanmakuMotionStepResult,
  isActiveDanmakuPinned,
  shouldRunDanmakuDisplaySync,
  stepDanmakuMotion
} from './DanmakuPinRules';
import {
  canBuildDanmakuSpriteInFrame,
  computeDanmakuSpriteMetrics,
  DANMAKU_SPRITE_CACHE_MAX_ENTRIES,
  DanmakuFrameRateRangeSpec,
  DanmakuSpriteMetrics,
  resolveDanmakuDisplaySyncFrameRate,
  shouldCacheDanmakuSprite,
  shouldRebuildDanmakuSpritesOnStyleChange
} from './DanmakuRenderCacheRules';
import {
  DanmakuSyncWatchdogAction,
  DanmakuTimeJumpAction,
  decideDanmakuTimeJump,
  evaluateDanmakuSyncWatchdog
} from './DanmakuResilienceRules';
import {
  DanmakuVerticalBand,
  resolveDanmakuVerticalBand,
  stepSmoothTopControlsAvoid
} from './DanmakuTopAvoidRules';
import {
  computePipDanmakuBaseFont,
  PipDanmakuDensitySpec,
  resolvePipDanmakuDensityCap,
  resolvePipDanmakuTopMargin,
  shouldStartDanmakuBgFallbackTimer
} from './PipDanmakuRules';

interface ActiveDanmaku {
  activeUid: number;
  item: DanmakuItem;
  normKey: string;
  baseText: string;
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
  isSticker: boolean;
  stickerUrl: string;
  stickerW: number;
  stickerH: number;
  stickerPrefix: string;
  inlineSegments: LiveTextSegment[] | null;
  sprite?: ImageBitmap | null;
  spritePadX?: number;
  spritePadY?: number;
  spriteW?: number;
  spriteH?: number;
  spriteForSelf?: boolean;
}

interface DensitySpec {
  maxActive: number;
  maxPerFrame: number;
  gapPx: number;
}

export interface DanmakuHitMatch {
  item: DanmakuItem;
  x: number;
  y: number;
  width: number;
  height: number;
}

/** 供 PlayerPage / StoryPage 点击命中屏幕上正在飘过的弹幕，并通过零拷贝直通通道同步弹幕列表/进度/倍速，避免 ArkUI @Prop 高频深拷贝数千条弹幕引发卡顿 */
export class DanmakuHitBridge {
  hitTest: (x: number, y: number) => DanmakuItem | null = () => null;
  hitTestMatch: (x: number, y: number) => DanmakuHitMatch | null = () => null;

  private liveHandler: ((item: DanmakuItem) => void) | null = null;
  private localHandler: ((item: DanmakuItem) => void) | null = null;
  private clearLiveHandler: (() => void) | null = null;
  private mirror: DanmakuHitBridge | null = null;

  private latestItems: DanmakuItem[] = [];
  private latestTimeMs: number = 0;
  private latestSpeed: number = 1.0;
  private pinnedItem: DanmakuItem | null = null;
  private itemsListener: ((items: DanmakuItem[]) => void) | null = null;
  private speedListener: ((speed: number) => void) | null = null;
  private pinnedListener: ((item: DanmakuItem | null) => void) | null = null;

  /** 挂载独立次级镜像桥（供系统画中画 customUIController 共享弹幕列表/进度/倍速/实时流，绝不干扰主播放页监听与点击命中） */
  setMirror(mirror: DanmakuHitBridge | null): void {
    this.mirror = mirror;
    if (mirror !== null) {
      mirror.setTimeMs(this.latestTimeMs);
      mirror.setPlaybackSpeed(this.latestSpeed);
      mirror.setItems(this.latestItems);
    }
  }

  bindLiveHandlers(
    onLive: (item: DanmakuItem) => void,
    onLocal: (item: DanmakuItem) => void,
    onClearLive: () => void
  ): void {
    this.liveHandler = onLive;
    this.localHandler = onLocal;
    this.clearLiveHandler = onClearLive;
  }

  pushLive(item: DanmakuItem): void {
    if (this.liveHandler !== null) {
      this.liveHandler(item);
    }
    if (this.mirror !== null) {
      this.mirror.pushLive(item);
    }
  }

  pushLocal(item: DanmakuItem): void {
    if (this.localHandler !== null) {
      this.localHandler(item);
    }
    if (this.mirror !== null) {
      this.mirror.pushLocal(item);
    }
  }

  clearLive(): void {
    if (this.clearLiveHandler !== null) {
      this.clearLiveHandler();
    }
    if (this.mirror !== null) {
      this.mirror.clearLive();
    }
  }

  bindOverlay(
    onItems: (items: DanmakuItem[]) => void,
    onSpeed: (speed: number) => void,
    onPinned?: (item: DanmakuItem | null) => void
  ): void {
    this.itemsListener = onItems;
    this.speedListener = onSpeed;
    this.pinnedListener = onPinned ?? null;
    onItems(this.latestItems);
    onSpeed(this.latestSpeed);
    if (this.pinnedListener !== null) {
      this.pinnedListener(this.pinnedItem);
    }
  }

  unbindOverlay(): void {
    this.itemsListener = null;
    this.speedListener = null;
    this.pinnedListener = null;
    this.liveHandler = null;
    this.localHandler = null;
    this.clearLiveHandler = null;
  }

  setItems(items: DanmakuItem[]): void {
    this.latestItems = items;
    if (items.length === 0 && this.pinnedItem !== null) {
      this.pinnedItem = null;
      if (this.pinnedListener !== null) {
        this.pinnedListener(null);
      }
    }
    if (this.itemsListener !== null) {
      this.itemsListener(items);
    }
    if (this.mirror !== null) {
      this.mirror.setItems(items);
    }
  }

  setPinnedDanmaku(item: DanmakuItem | null): void {
    this.pinnedItem = item;
    if (this.pinnedListener !== null) {
      this.pinnedListener(item);
    }
  }

  getPinnedDanmaku(): DanmakuItem | null {
    return this.pinnedItem;
  }

  setTimeMs(ms: number): void {
    const clean: number = Number.isFinite(ms) && ms >= 0 ? ms : 0;
    this.latestTimeMs = clean;
    if (this.mirror !== null) {
      this.mirror.setTimeMs(clean);
    }
  }

  getTimeMs(): number {
    return this.latestTimeMs;
  }

  setPlaybackSpeed(speed: number): void {
    const clean: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    if (Math.abs(clean - this.latestSpeed) < 0.001) {
      return;
    }
    this.latestSpeed = clean;
    if (this.speedListener !== null) {
      this.speedListener(clean);
    }
    if (this.mirror !== null) {
      this.mirror.setPlaybackSpeed(clean);
    }
  }

  getPlaybackSpeed(): number {
    return this.latestSpeed;
  }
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

/** 根据画布尺寸与自适应开关计算基准字号（小屏半窗更精致，全屏与平板更舒展） */
export function computeDanmakuBaseFont(
  canvasW: number,
  canvasH: number,
  fontScale: number,
  adaptiveSize: boolean
): number {
  const clampedScale: number = Math.max(0.5, Math.min(1.6, Number.isFinite(fontScale) ? fontScale : 0.9));
  let refBase: number = 15;
  if (adaptiveSize) {
    if (canvasH > 0 && canvasH < 300) {
      refBase = 13;
    } else if (canvasW >= 680 && canvasH >= 520) {
      refBase = 16.5;
    } else if (canvasH >= 520) {
      refBase = 15.5;
    } else {
      refBase = 14.5;
    }
  }
  return Math.max(8, Math.min(34, Math.round(refBase * clampedScale)));
}

/** 拼装 CanvasRenderingContext2D 字体描述符 */
export function danmakuFontString(
  weightMode: string,
  fontPx: number,
  fontFamily: string = DANMAKU_FONT_DEFAULT
): string {
  const prefix: string = weightMode === 'bold'
    ? 'bold '
    : (weightMode === 'normal' ? 'normal ' : '500 ');
  const resolvedFamily: string = DanmakuFontManager.resolveCanvasFontFamily(fontFamily, weightMode);
  return prefix + Math.max(8, Math.round(fontPx)) + 'vp ' + resolvedFamily;
}

/** 判断弹幕色值是否过暗（暗色文字自动切换浅色描边防在暗场景中隐身） */
export function isDarkDanmakuColor(hexRaw: string): boolean {
  const clean: string = hexRaw.trim().replace('#', '');
  if (clean.length !== 6 && clean.length !== 8) {
    return false;
  }
  const rgbHex: string = clean.length === 8 ? clean.substring(2) : clean;
  const r: number = parseInt(rgbHex.substring(0, 2), 16);
  const g: number = parseInt(rgbHex.substring(2, 4), 16);
  const b: number = parseInt(rgbHex.substring(4, 6), 16);
  if (!Number.isFinite(r) || !Number.isFinite(g) || !Number.isFinite(b)) {
    return false;
  }
  return (0.299 * r + 0.587 * g + 0.114 * b) < 62;
}

/** 通用圆角矩形路径绘制（零 API 版本依赖） */
function traceRoundedRect(
  ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
): void {
  const rad: number = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
  ctx.beginPath();
  ctx.moveTo(x + rad, y);
  ctx.lineTo(x + w - rad, y);
  ctx.arcTo(x + w, y, x + w, y + rad, rad);
  ctx.lineTo(x + w, y + h - rad);
  ctx.arcTo(x + w, y + h, x + w - rad, y + h, rad);
  ctx.lineTo(x + rad, y + h);
  ctx.arcTo(x, y + h, x, y + h - rad, rad);
  ctx.lineTo(x, y + rad);
  ctx.arcTo(x, y, x + rad, y, rad);
  ctx.closePath();
}

/**
 * 统一弹幕文字渲染函数（供 DanmakuOverlay 实时画布与 DanmakuPreviewCard 样式预览共用，确保所见即所得）：
 * - 精准 textBaseline='top' 对齐；
 * - 支持描边 / 柔和阴影 / 描边+阴影 / 无描边 4 种样式与连续描边强度；
 * - 暗色文字自动切换浅色描边，自己发送的弹幕绘制柔和胶囊边框标识。
 */
export function renderStyledDanmakuText(
  ctx: CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D,
  text: string,
  x: number,
  y: number,
  fontPx: number,
  rawColorHex: string,
  strokeStyle: string,
  strokeWidth: number,
  fontWeightMode: string,
  uniformWhite: boolean,
  isSelf: boolean,
  boxWidth: number,
  fontFamily: string = DANMAKU_FONT_DEFAULT
): void {
  const drawColor: string = (uniformWhite && !isSelf) ? '#FFFFFF' : (rawColorHex !== '' ? rawColorHex : '#FFFFFF');
  const darkInk: boolean = isDarkDanmakuColor(drawColor);
  const clampedStroke: number = Math.max(0.5, Math.min(3.0, Number.isFinite(strokeWidth) ? strokeWidth : 1.4));
  const scaledStroke: number = Math.max(0.75, clampedStroke * (fontPx / 15));

  ctx.textBaseline = 'top';
  ctx.font = danmakuFontString(fontWeightMode, fontPx, fontFamily);

  if (isSelf) {
    const padX: number = 6;
    const padY: number = 2;
    const pillW: number = Math.max(24, boxWidth + padX * 2 - 8);
    const pillH: number = fontPx + padY * 2 + 2;
    ctx.save();
    traceRoundedRect(ctx, x - padX, y - padY, pillW, pillH, pillH * 0.5);
    ctx.fillStyle = 'rgba(0,0,0,0.34)';
    ctx.fill();
    ctx.lineWidth = 1.1;
    ctx.strokeStyle = 'rgba(255,255,255,0.82)';
    ctx.stroke();
    ctx.restore();
  }

  const useShadow: boolean = strokeStyle === 'shadow' || strokeStyle === 'both';
  const useOutline: boolean = strokeStyle === 'outline' || strokeStyle === 'both';

  if (useShadow) {
    ctx.shadowColor = darkInk ? 'rgba(255,255,255,0.75)' : 'rgba(0,0,0,0.88)';
    ctx.shadowBlur = Math.max(2, clampedStroke * 2.2);
    ctx.shadowOffsetX = 0.6;
    ctx.shadowOffsetY = 1.1;
  } else {
    ctx.shadowBlur = 0;
    ctx.shadowOffsetX = 0;
    ctx.shadowOffsetY = 0;
    ctx.shadowColor = 'rgba(0,0,0,0)';
  }

  if (useOutline) {
    ctx.lineJoin = 'round';
    ctx.miterLimit = 2;
    ctx.lineWidth = strokeStyle === 'both' ? Math.max(0.7, scaledStroke * 0.8) : scaledStroke;
    ctx.strokeStyle = darkInk ? 'rgba(255,255,255,0.78)' : 'rgba(0,0,0,0.82)';
    ctx.strokeText(text, x, y);
    // 描边+阴影模式下阴影已在 strokeText 阶段完成单次模糊，fillText 前清零避免同帧双次高斯模糊
    if (useShadow) {
      ctx.shadowBlur = 0;
      ctx.shadowOffsetX = 0;
      ctx.shadowOffsetY = 0;
      ctx.shadowColor = 'rgba(0,0,0,0)';
    }
  }

  ctx.fillStyle = drawColor;
  ctx.fillText(text, x, y);

  if (useShadow && !useOutline) {
    ctx.shadowBlur = 0;
    ctx.shadowOffsetX = 0;
    ctx.shadowOffsetY = 0;
    ctx.shadowColor = 'rgba(0,0,0,0)';
  }
}

/**
 * 原生高帧率弹幕渲染层（CanvasRenderingContext2D + DisplaySync 锁屏刷新率）：
 * - 精准顶部对齐（textBaseline='top' + 可调顶部边距），彻底消除顶部冗余空白；
 * - 支持窗口/全屏/平板自适应字号、50%~160% 连续缩放、4 种描边阴影风格与 3 档字重；
 * - 支持同屏密度控制、智能权重过滤、强制纯白、底部避让字幕、直播昵称前缀与自己弹幕高亮边框；
 * - 任意外观或屏蔽参数变化时，即时重排并重绘当前画面（暂停态也所见即所得）。
 */
@Component
export struct DanmakuOverlay {
  @Prop isLive: boolean = false;
  @Prop @Watch('onPlayingChange') isPlaying: boolean = false;
  @Prop @Watch('onTransitionPauseChange') pausedForTransition: boolean = false;
  @Prop allowInBackground: boolean = false;
  @Prop @Watch('onStyleChanged') compactPipMode: boolean = false;
  @Prop @Watch('onEnabledChange') dmEnabled: boolean = true;
  @Prop @Watch('onSeekRevision') seekRevision: number = 0;
  @Prop @Watch('onStyleChanged') opacityLevel: number = 0.85;
  @Prop @Watch('onStyleChanged') fontScale: number = 0.9;
  @Prop @Watch('onStyleChanged') displayArea: number = 0.35;
  @Prop @Watch('onStyleChanged') speedScale: number = 1.0;
  @Prop @Watch('onStyleChanged') lineHeightScale: number = 1.28;
  @Prop @Watch('onStyleChanged') strokeStyle: string = 'outline';
  @Prop @Watch('onStyleChanged') strokeWidth: number = 1.4;
  @Prop @Watch('onStyleChanged') fontWeightMode: string = 'medium';
  @Prop @Watch('onStyleChanged') fontFamily: string = DANMAKU_FONT_DEFAULT;
  @StorageLink(StorageKeys.DANMAKU_FONT_REV) @Watch('onStyleChanged') danmakuFontRev: number = 0;
  @StorageLink(StorageKeys.APP_IN_BACKGROUND) @Watch('onAppBackgroundChange') appInBackground: boolean = false;
  @StorageLink(StorageKeys.FREE_WINDOW_MODE) @Watch('onFreeWindowModeChange') freeWindowMode: boolean = false;
  @Prop @Watch('onStyleChanged') topMargin: number = 2;
  @Prop @Watch('onTopControlsAvoidChange') topControlsAvoid: number = 0;
  @Prop @Watch('onStyleChanged') bottomAvoid: number = 10;
  @Prop @Watch('onStyleChanged') densityMode: string = 'balanced';
  @Prop @Watch('onStyleChanged') minWeight: number = 0;
  @Prop @Watch('onStyleChanged') adaptiveSize: boolean = true;
  @Prop @Watch('onStyleChanged') uniformWhite: boolean = false;
  @Prop @Watch('onStyleChanged') liveShowUser: boolean = false;
  @Prop @Watch('onStyleChanged') blockScroll: boolean = false;
  @Prop @Watch('onStyleChanged') blockTop: boolean = false;
  @Prop @Watch('onStyleChanged') blockBottom: boolean = false;
  @Prop @Watch('onStyleChanged') blockColor: boolean = false;
  @Prop @Watch('onStyleChanged') mergeDup: boolean = true;
  @Prop @Watch('onStyleChanged') mergeScaleOn: boolean = true;
  @Prop @Watch('onStyleChanged') mergeThreshold: number = 2;
  @Prop @Watch('onStyleChanged') mergeRate: number = 0.15;
  @Prop @Watch('onStyleChanged') blockedWords: string[] = [];
  @Prop @Watch('onStyleChanged') blockedHashes: string[] = [];
  hitBridge: DanmakuHitBridge | null = null;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private sync: displaySync.DisplaySync | null = null;
  private canvasW: number = 0;
  private canvasH: number = 0;
  private liveItems: DanmakuItem[] = [];
  private livePlaybackSpeed: number = 1.0;
  private active: ActiveDanmaku[] = [];
  private recentTexts: Map<string, number> = new Map<string, number>();
  private recentCounts: Map<string, number> = new Map<string, number>();
  private spawnedIds: Set<string> = new Set<string>();
  private cursorIdx: number = 0;
  private lastFrameNs: number = 0;
  private lastVideoMs: number = 0;
  private liveClockMs: number = 0;
  private pendingLive: DanmakuItem[] = [];
  private canvasDirty: boolean = false;
  private lastDirtyMinY: number = 0;
  private lastDirtyMaxY: number = 0;
  private canvasReady: boolean = false;
  private mounted: boolean = false;
  private syncRunning: boolean = false;
  private framesSinceSyncStart: number = 0;
  private syncRestartAttempts: number = 0;
  private syncWatchdogTimer: number = -1;
  private bgFallbackTimer: number = -1;
  private pipDriverLogged: string = '';
  private needsRelayoutAfterTransition: boolean = false;
  private lastStyleFingerprint: string = '';
  private lastGlyphFingerprint: string = '';
  private spritesBuiltThisFrame: number = 0;
  private boundHitTest: ((x: number, y: number) => DanmakuItem | null) | null = null;
  private boundHitTestMatch: ((x: number, y: number) => DanmakuHitMatch | null) | null = null;
  private nextActiveUid: number = 1;
  private lastHitActiveUid: number = -1;
  private lastHitItem: DanmakuItem | null = null;
  private pinnedActiveUid: number = -1;
  private pinnedItemId: string = '';
  private pinnedFixedElapsedMs: number = 0;
  private emoteCache: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private emoteLoading: Set<string> = new Set<string>();
  private emoteFailed: Set<string> = new Set<string>();
  private emoteReleaseTimers: Set<number> = new Set<number>();
  private spriteCount: number = 0;
  private animatedTopControlsAvoid: number = 0;

  private releaseActiveSprite(a: ActiveDanmaku): void {
    const bmp: ImageBitmap | null | undefined = a.sprite;
    if (bmp !== undefined && bmp !== null) {
      a.sprite = null;
      this.spriteCount = Math.max(0, this.spriteCount - 1);
      try {
        bmp.close();
      } catch (_ce) {
      }
    }
  }

  private releaseAllActiveSprites(): void {
    for (let i = 0; i < this.active.length; i++) {
      this.releaseActiveSprite(this.active[i]);
    }
    this.spriteCount = 0;
  }

  /** 将纯文本弹幕在生成/重排期一次性离屏预栅格化为 ImageBitmap，消除每帧 60~120Hz 重复描边与阴影开销 */
  private buildDanmakuSprite(a: ActiveDanmaku): void {
    this.releaseActiveSprite(a);
    const isSelfFlag: boolean = a.item.isSelf === true;
    const metrics: DanmakuSpriteMetrics = computeDanmakuSpriteMetrics(
      a.width,
      a.fontPx,
      this.strokeWidth,
      this.strokeStyle,
      isSelfFlag
    );
    if (!shouldCacheDanmakuSprite({
      isSticker: a.isSticker,
      hasInlineSegments: a.inlineSegments !== null,
      textLength: a.displayText.length,
      widthVp: metrics.widthVp,
      heightVp: metrics.heightVp,
      currentCachedCount: this.spriteCount,
      maxCacheEntries: DANMAKU_SPRITE_CACHE_MAX_ENTRIES
    })) {
      return;
    }
    try {
      const off: OffscreenCanvas = new OffscreenCanvas(metrics.widthVp, metrics.heightVp);
      const offCtx: OffscreenCanvasRenderingContext2D = off.getContext('2d', this.settings);
      renderStyledDanmakuText(
        offCtx,
        a.displayText,
        metrics.padX,
        metrics.padY,
        a.fontPx,
        a.item.colorHex,
        this.strokeStyle,
        this.strokeWidth,
        this.fontWeightMode,
        this.uniformWhite,
        isSelfFlag,
        a.width,
        this.fontFamily
      );
      const bmp: ImageBitmap = off.transferToImageBitmap();
      a.sprite = bmp;
      a.spritePadX = metrics.padX;
      a.spritePadY = metrics.padY;
      a.spriteW = metrics.widthVp;
      a.spriteH = metrics.heightVp;
      a.spriteForSelf = isSelfFlag;
      this.spriteCount += 1;
      this.spritesBuiltThisFrame += 1;
    } catch (_se) {
      a.sprite = null;
    }
  }

  private queryDisplayMaxRefreshHz(): number {
    try {
      const d: display.Display = SafeArea.currentWindowDisplay();
      let maxHz: number = (d !== undefined && Number.isFinite(d.refreshRate) && d.refreshRate > 0) ? d.refreshRate : 60;
      const supported: Array<number> | undefined = d.supportedRefreshRates;
      if (Array.isArray(supported)) {
        for (let i = 0; i < supported.length; i++) {
          const hz: number = supported[i];
          if (Number.isFinite(hz) && hz > maxHz) {
            maxHz = hz;
          }
        }
      }
      return maxHz;
    } catch (_e) {
      return 60;
    }
  }

  private schedulePixelMapRelease(pm: image.PixelMap): void {
    const tid: number = setTimeout(() => {
      this.emoteReleaseTimers.delete(tid);
      try {
        void pm.release();
      } catch (_e) {
      }
    }, 150);
    this.emoteReleaseTimers.add(tid);
  }

  private clearEmoteCache(immediate: boolean): void {
    this.emoteReleaseTimers.forEach((tid: number) => {
      clearTimeout(tid);
    });
    this.emoteReleaseTimers.clear();
    const toRelease: image.PixelMap[] = [];
    this.emoteCache.forEach((pm: image.PixelMap) => {
      toRelease.push(pm);
    });
    this.emoteCache.clear();
    this.emoteLoading.clear();
    this.emoteFailed.clear();
    for (let i = 0; i < toRelease.length; i++) {
      if (immediate) {
        try {
          void toRelease[i].release();
        } catch (_e) {
        }
      } else {
        this.schedulePixelMapRelease(toRelease[i]);
      }
    }
  }

  private ensureEmotePixelMap(url: string): void {
    if (!this.mounted || url === '' || this.emoteCache.has(url) || this.emoteLoading.has(url) || this.emoteFailed.has(url)) {
      return;
    }
    this.emoteLoading.add(url);
    void (async () => {
      let imgSrc: image.ImageSource | null = null;
      let pm: image.PixelMap | null = null;
      try {
        const buf: ArrayBuffer | null = await BiliHttp.getBytesShort(url);
        if (!this.mounted || buf === null || buf.byteLength <= 0) {
          this.emoteFailed.add(url);
          return;
        }
        imgSrc = image.createImageSource(buf);
        pm = await imgSrc.createPixelMap();
        if (!this.mounted) {
          void pm.release();
          pm = null;
          return;
        }
        if (this.emoteCache.has(url)) {
          const oldPm: image.PixelMap | undefined = this.emoteCache.get(url);
          this.emoteCache.delete(url);
          if (oldPm !== undefined) {
            this.schedulePixelMapRelease(oldPm);
          }
        }
        this.emoteCache.set(url, pm);
        pm = null;
        while (this.emoteCache.size > 48) {
          const oldestKey: string | undefined = this.emoteCache.keys().next().value as string | undefined;
          if (oldestKey === undefined) {
            break;
          }
          const evicted: image.PixelMap | undefined = this.emoteCache.get(oldestKey);
          this.emoteCache.delete(oldestKey);
          if (evicted !== undefined) {
            this.schedulePixelMapRelease(evicted);
          }
        }
        if (this.mounted && this.dmEnabled && this.active.length > 0 && !this.isPlaying) {
          this.renderCurrentFrame();
        }
      } catch (_e) {
        this.emoteFailed.add(url);
        if (pm !== null) {
          try {
            void pm.release();
          } catch (_re) {
          }
        }
      } finally {
        this.emoteLoading.delete(url);
        if (imgSrc !== null) {
          try {
            await imgSrc.release();
          } catch (_ie) {
          }
        }
      }
    })();
  }

  private buildInlineSegments(item: DanmakuItem): LiveTextSegment[] | null {
    if (!this.isLive || item.inlineEmoteUrls === undefined) {
      return null;
    }
    const keys: string[] = Object.keys(item.inlineEmoteUrls);
    if (keys.length === 0) {
      return null;
    }
    const segs: LiveTextSegment[] = tokenizeLiveDanmakuText(item.content, undefined, item.inlineEmoteUrls);
    let hasAnyEmote: boolean = false;
    for (let i = 0; i < segs.length; i++) {
      if (segs[i].isEmote && segs[i].url !== '') {
        hasAnyEmote = true;
        this.ensureEmotePixelMap(segs[i].url);
      }
    }
    if (!hasAnyEmote) {
      return null;
    }
    if (this.isLive && item.replyUname !== undefined && item.replyUname.trim() !== '') {
      const cleanReply: string = item.replyUname.trim();
      if (!item.content.startsWith('@' + cleanReply)) {
        const shortReply: string = cleanReply.length > 10 ? (cleanReply.substring(0, 10) + '\u2026') : cleanReply;
        segs.unshift({ isEmote: false, text: '@' + shortReply + ' ', url: '' });
      }
    }
    if (this.liveShowUser && item.senderName !== undefined && item.senderName.trim() !== '') {
      const rawName: string = item.senderName.trim();
      const shortName: string = rawName.length > 8 ? (rawName.substring(0, 8) + '\u2026') : rawName;
      segs.unshift({ isEmote: false, text: shortName + ': ', url: '' });
    }
    return segs;
  }

  private measureInlineSegmentsWidth(segs: LiveTextSegment[], fontPx: number): number {
    this.ctx.font = danmakuFontString(this.fontWeightMode, fontPx, this.fontFamily);
    const iconSize: number = Math.round(fontPx * 1.32);
    let total: number = 0;
    for (let i = 0; i < segs.length; i++) {
      if (segs[i].isEmote && segs[i].url !== '') {
        total += iconSize + 3;
      } else if (segs[i].text !== '') {
        total += this.ctx.measureText(segs[i].text).width;
      }
    }
    return Math.max(28, total + 8);
  }

  private formatStickerPrefix(item: DanmakuItem): string {
    if (this.isLive && this.liveShowUser && item.senderName !== undefined && item.senderName.trim() !== '') {
      const rawName: string = item.senderName.trim();
      const shortName: string = rawName.length > 8 ? (rawName.substring(0, 8) + '\u2026') : rawName;
      return shortName + ': ';
    }
    return '';
  }

  private isReadableStickerFallback(raw: string): boolean {
    const clean: string = raw.trim();
    if (clean === '') {
      return false;
    }
    return !clean.startsWith('official_') && !clean.startsWith('room_') && !clean.startsWith('upower_');
  }

  private computeGlyphFingerprint(): string {
    return this.currentBaseFont() + '|' +
      this.fontScale + '|' +
      this.strokeStyle + '|' +
      this.strokeWidth + '|' +
      this.fontWeightMode + '|' +
      this.fontFamily + '|' +
      this.danmakuFontRev + '|' +
      (this.compactPipMode ? '1' : '0') + '|' +
      (this.adaptiveSize ? '1' : '0') + '|' +
      (this.uniformWhite ? '1' : '0') + '|' +
      (this.liveShowUser ? '1' : '0') + '|' +
      (this.mergeDup ? '1' : '0') + '|' +
      (this.mergeScaleOn ? '1' : '0') + '|' +
      this.mergeThreshold + '|' +
      this.mergeRate;
  }

  private computeStyleFingerprint(): string {
    return this.opacityLevel + '|' +
      this.fontScale + '|' +
      this.displayArea + '|' +
      this.speedScale + '|' +
      this.lineHeightScale + '|' +
      this.strokeStyle + '|' +
      this.strokeWidth + '|' +
      this.fontWeightMode + '|' +
      this.fontFamily + '|' +
      this.danmakuFontRev + '|' +
      this.topMargin + '|' +
      this.bottomAvoid + '|' +
      this.densityMode + '|' +
      this.minWeight + '|' +
      (this.adaptiveSize ? '1' : '0') + '|' +
      (this.uniformWhite ? '1' : '0') + '|' +
      (this.liveShowUser ? '1' : '0') + '|' +
      (this.blockScroll ? '1' : '0') + '|' +
      (this.blockTop ? '1' : '0') + '|' +
      (this.blockBottom ? '1' : '0') + '|' +
      (this.blockColor ? '1' : '0') + '|' +
      (this.mergeDup ? '1' : '0') + '|' +
      (this.mergeScaleOn ? '1' : '0') + '|' +
      this.mergeThreshold + '|' +
      this.mergeRate + '|' +
      this.blockedWords.join('\u0001') + '|' +
      this.blockedHashes.join('\u0001');
  }

  aboutToAppear(): void {
    this.mounted = true;
    this.animatedTopControlsAvoid = this.resolveTargetControlsAvoid();
    this.lastStyleFingerprint = this.computeStyleFingerprint();
    this.lastGlyphFingerprint = this.computeGlyphFingerprint();
    if (this.hitBridge !== null) {
      this.boundHitTestMatch = (tapX: number, tapY: number): DanmakuHitMatch | null => {
        return this.findDanmakuMatchAt(tapX, tapY);
      };
      this.boundHitTest = (tapX: number, tapY: number): DanmakuItem | null => {
        const hit: DanmakuHitMatch | null = this.findDanmakuMatchAt(tapX, tapY);
        return hit !== null ? hit.item : null;
      };
      this.hitBridge.hitTest = this.boundHitTest;
      this.hitBridge.hitTestMatch = this.boundHitTestMatch;
      this.hitBridge.bindLiveHandlers(
        (item: DanmakuItem): void => {
          if (!this.mounted || !this.dmEnabled) {
            return;
          }
          this.pendingLive.push(item);
          if (this.pendingLive.length > 80) {
            this.pendingLive.splice(0, this.pendingLive.length - 80);
          }
          this.updateLoopState();
        },
        (item: DanmakuItem): void => {
          if (!this.mounted || !this.dmEnabled) {
            return;
          }
          if (item.id !== '') {
            this.rememberSpawnedId(item.id);
          }
          if (this.canvasW <= 0 || this.canvasH <= 0) {
            if (this.isLive) {
              this.pendingLive.push(item);
              this.updateLoopState();
            }
            return;
          }
          const nowMs: number = this.isLive ? this.liveClockMs : this.effectiveCurrentMs();
          const baseFont: number = this.currentBaseFont();
          const lineHeight: number = this.currentLineHeight(baseFont);
          const maxLanes: number = this.currentMaxLanes(lineHeight);
          this.spawnSingleDanmaku(item, nowMs, baseFont, lineHeight, maxLanes, true);
          this.renderCurrentFrame();
          this.updateLoopState();
        },
        (): void => {
          this.pendingLive = [];
          this.releaseAllActiveSprites();
          this.active = [];
          this.clearPinnedState();
          this.recentTexts.clear();
          this.recentCounts.clear();
          this.spawnedIds.clear();
          this.liveClockMs = 0;
          this.clearEmoteCache(false);
          this.clearCanvas();
          this.updateLoopState();
        }
      );
      this.hitBridge.bindOverlay(
        (items: DanmakuItem[]) => {
          this.onBridgeItemsChange(items);
        },
        (speed: number) => {
          this.onBridgeSpeedChange(speed);
        },
        (item: DanmakuItem | null) => {
          this.onBridgePinnedChange(item);
        }
      );
    }
    if (!this.isLive) {
      this.lastVideoMs = this.effectiveCurrentMs();
    }
    this.createDisplaySync();
    this.updateLoopState();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.disposeDisplaySync();
    if (this.hitBridge !== null && this.boundHitTest !== null && this.hitBridge.hitTest === this.boundHitTest) {
      this.hitBridge.unbindOverlay();
      this.hitBridge.hitTest = () => null;
      this.hitBridge.hitTestMatch = () => null;
    }
    this.boundHitTest = null;
    this.boundHitTestMatch = null;
    this.releaseAllActiveSprites();
    this.active = [];
    this.pendingLive = [];
    this.clearPinnedState();
    this.recentTexts.clear();
    this.recentCounts.clear();
    this.spawnedIds.clear();
    this.clearEmoteCache(true);
  }

  private runInUiContext(task: () => void): void {
    try {
      const uiCtx: UIContext = this.getUIContext();
      uiCtx.runScopedTask(task);
      return;
    } catch (_e) {
    }
    const fallbackUi: UIContext | null = AppCtx.ui();
    if (fallbackUi !== null) {
      try {
        fallbackUi.runScopedTask(task);
        return;
      } catch (_fe) {
      }
    }
    task();
  }

  private isBackgroundPaused(): boolean {
    return !this.allowInBackground && this.appInBackground;
  }

  private clearBgFallbackTimer(): void {
    if (this.bgFallbackTimer >= 0) {
      clearInterval(this.bgFallbackTimer);
      this.bgFallbackTimer = -1;
    }
  }

  private startBgFallbackTimer(): void {
    if (!this.allowInBackground || !this.mounted || this.bgFallbackTimer >= 0) {
      return;
    }
    this.bgFallbackTimer = setInterval(() => {
      if (!this.mounted || !this.shouldRunSyncNow()) {
        this.clearBgFallbackTimer();
        return;
      }
      this.runInUiContext(() => {
        if (this.mounted) {
          this.onFrame(Date.now() * 1000000, true);
        }
      });
    }, 16);
  }

  private clearSyncWatchdog(): void {
    if (this.syncWatchdogTimer >= 0) {
      clearTimeout(this.syncWatchdogTimer);
      this.syncWatchdogTimer = -1;
    }
  }

  private createDisplaySync(): void {
    this.disposeDisplaySync();
    const ds: displaySync.DisplaySync = displaySync.create();
    try {
      const fpsSpec: DanmakuFrameRateRangeSpec = resolveDanmakuDisplaySyncFrameRate(
        this.queryDisplayMaxRefreshHz(),
        this.freeWindowMode
      );
      ds.setExpectedFrameRateRange({ expected: fpsSpec.expected, min: fpsSpec.min, max: fpsSpec.max });
    } catch (_e) {
    }
    ds.on('frame', (info: displaySync.IntervalInfo) => {
      const tsNs: number = resolveDanmakuFrameTimestampNs(info.timestamp, info.targetTimestamp, this.lastFrameNs);
      this.onFrame(tsNs, false);
    });
    this.sync = ds;
  }

  private onFreeWindowModeChange(): void {
    if (this.sync === null) {
      return;
    }
    try {
      const fpsSpec: DanmakuFrameRateRangeSpec = resolveDanmakuDisplaySyncFrameRate(
        this.queryDisplayMaxRefreshHz(),
        this.freeWindowMode
      );
      this.sync.setExpectedFrameRateRange({ expected: fpsSpec.expected, min: fpsSpec.min, max: fpsSpec.max });
    } catch (_e) {
    }
  }

  private disposeDisplaySync(): void {
    this.clearSyncWatchdog();
    this.clearBgFallbackTimer();
    this.syncRunning = false;
    this.framesSinceSyncStart = 0;
    this.lastFrameNs = 0;
    if (this.sync !== null) {
      const oldSync: displaySync.DisplaySync = this.sync;
      this.sync = null;
      try {
        oldSync.stop();
        oldSync.off('frame');
      } catch (_e) {
      }
    }
  }

  private armSyncWatchdog(): void {
    this.clearSyncWatchdog();
    const delayMs: number = this.allowInBackground ? 260 : 450;
    this.syncWatchdogTimer = setTimeout(() => {
      this.syncWatchdogTimer = -1;
      if (!this.mounted || this.isBackgroundPaused()) {
        return;
      }
      const wantRun: boolean = this.shouldRunSyncNow();
      if (shouldStartDanmakuBgFallbackTimer(
        this.allowInBackground,
        wantRun,
        this.syncRunning,
        this.framesSinceSyncStart,
        this.syncRestartAttempts
      )) {
        this.startBgFallbackTimer();
        return;
      }
      const action: DanmakuSyncWatchdogAction = evaluateDanmakuSyncWatchdog(
        wantRun,
        this.syncRunning,
        this.framesSinceSyncStart,
        this.syncRestartAttempts,
        4
      );
      if (action === 'ok' || action === 'give_up') {
        return;
      }
      this.syncRestartAttempts += 1;
      DiagLog.record('DM', 'sync_watchdog action=' + action + ' try=' + String(this.syncRestartAttempts) +
        ' live=' + (this.isLive ? '1' : '0') + ' items=' + String(this.liveItems.length));
      if (action === 'recreate') {
        this.createDisplaySync();
      }
      this.updateLoopState(true);
    }, delayMs);
  }

  private rememberSpawnedId(id: string): void {
    if (id === '') {
      return;
    }
    this.spawnedIds.add(id);
    if (this.spawnedIds.size > 480) {
      this.spawnedIds.clear();
      this.spawnedIds.add(id);
    }
  }

  private densitySpec(): DensitySpec {
    let base: DensitySpec = { maxActive: 36, maxPerFrame: 4, gapPx: 32 };
    if (this.densityMode === 'sparse') {
      base = { maxActive: 18, maxPerFrame: 2, gapPx: 52 };
    } else if (this.densityMode === 'dense') {
      base = { maxActive: 65, maxPerFrame: 6, gapPx: 20 };
    } else if (this.densityMode === 'unlimited') {
      base = { maxActive: 100, maxPerFrame: 10, gapPx: 12 };
    }
    if (!this.compactPipMode) {
      return base;
    }
    const cap: PipDanmakuDensitySpec = resolvePipDanmakuDensityCap(this.densityMode, base.maxActive, base.gapPx);
    return {
      maxActive: cap.maxActive,
      maxPerFrame: Math.min(base.maxPerFrame, 4),
      gapPx: cap.gapPx
    };
  }

  private currentBaseFont(): number {
    if (this.compactPipMode) {
      return computePipDanmakuBaseFont(this.canvasW, this.canvasH, this.fontScale, this.adaptiveSize);
    }
    return computeDanmakuBaseFont(this.canvasW, this.canvasH, this.fontScale, this.adaptiveSize);
  }

  private currentLineHeight(baseFont: number): number {
    const lhScale: number = Math.max(1.05, Math.min(2.2, Number.isFinite(this.lineHeightScale) ? this.lineHeightScale : 1.28));
    return Math.max(baseFont + 2, Math.round(baseFont * lhScale));
  }

  private currentUserTopPad(): number {
    if (this.compactPipMode) {
      return resolvePipDanmakuTopMargin(this.topMargin);
    }
    return Math.max(0, Math.min(48, Math.round(Number.isFinite(this.topMargin) ? this.topMargin : 2)));
  }

  private resolveTargetControlsAvoid(): number {
    if (this.compactPipMode) {
      return 0;
    }
    const raw: number = Number.isFinite(this.topControlsAvoid) && this.topControlsAvoid > 0
      ? Math.round(this.topControlsAvoid)
      : 0;
    return Math.min(180, raw);
  }

  private currentVerticalBand(lineHeight: number, useTargetAvoid: boolean = false): DanmakuVerticalBand {
    const avoidVp: number = useTargetAvoid
      ? this.resolveTargetControlsAvoid()
      : (this.compactPipMode ? 0 : this.animatedTopControlsAvoid);
    return resolveDanmakuVerticalBand(
      this.canvasH,
      this.displayArea,
      lineHeight,
      this.currentUserTopPad(),
      avoidVp,
      this.currentBottomPad()
    );
  }

  private currentBottomPad(): number {
    const minPad: number = this.compactPipMode ? 2 : 6;
    return Math.max(minPad, Math.min(140, Math.round(Number.isFinite(this.bottomAvoid) ? this.bottomAvoid : 10)));
  }

  private currentMaxLanes(lineHeight: number): number {
    return this.currentVerticalBand(lineHeight, true).maxLanes;
  }

  private computeLaneY(mode: number, lane: number, lineHeight: number, fontPx: number): number {
    const topPad: number = this.currentVerticalBand(lineHeight, false).topPadVp;
    const vertInset: number = Math.max(0, Math.round((lineHeight - fontPx) * 0.5));
    if (mode === 4) {
      const botPad: number = this.currentBottomPad();
      const rawY: number = this.canvasH - botPad - (lane + 1) * lineHeight + vertInset;
      return Math.max(topPad, rawY);
    }
    return topPad + lane * lineHeight + vertInset;
  }

  private repositionActiveLanesY(): void {
    if (this.active.length === 0 || this.canvasH <= 0) {
      return;
    }
    const baseFont: number = this.currentBaseFont();
    const lineHeight: number = this.currentLineHeight(baseFont);
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (this.isActivePinned(a)) {
        continue;
      }
      a.y = this.computeLaneY(a.item.mode, a.lane, lineHeight, a.fontPx);
    }
  }

  private pruneOverflowLanesForTargetAvoid(): void {
    if (this.active.length === 0 || this.canvasH <= 0) {
      return;
    }
    const baseFont: number = this.currentBaseFont();
    const lineHeight: number = this.currentLineHeight(baseFont);
    const maxLanes: number = this.currentMaxLanes(lineHeight);
    let writeIdx: number = 0;
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (!this.isActivePinned(a) && (
        (a.item.mode !== 4 && a.lane >= maxLanes) ||
        (a.item.mode === 4 && a.lane >= Math.min(maxLanes, 4))
      )) {
        this.releaseActiveSprite(a);
        continue;
      }
      if (writeIdx !== i) {
        this.active[writeIdx] = a;
      }
      writeIdx += 1;
    }
    if (writeIdx !== this.active.length) {
      this.active.length = writeIdx;
    }
  }

  private formatBaseText(item: DanmakuItem): string {
    return formatLiveOverlayDanmakuText(
      item.content,
      this.isLive,
      this.liveShowUser,
      item.senderName,
      item.replyUname
    );
  }

  private effectiveCurrentMs(): number {
    if (this.isLive || this.hitBridge === null) {
      return 0;
    }
    return this.hitBridge.getTimeMs();
  }

  private computeScrollSpeed(measuredW: number): number {
    const speedFactor: number = this.isLive ? 1.0 : Math.max(0.5, this.livePlaybackSpeed);
    const spScale: number = Math.max(0.5, Math.min(2.0, Number.isFinite(this.speedScale) ? this.speedScale : 1.0));
    // 按画布宽度平滑调整过屏基准时间，避免窄竖屏太慢或宽平板过快
    const baseDurSec: number = Math.max(5.5, Math.min(9.0, 5.0 + this.canvasW / 220));
    return (this.canvasW + measuredW) / (baseDurSec / spScale) * speedFactor;
  }

  private clearPinnedState(): void {
    this.pinnedActiveUid = -1;
    this.pinnedItemId = '';
    this.pinnedFixedElapsedMs = 0;
    this.lastHitActiveUid = -1;
    this.lastHitItem = null;
  }

  private isActivePinned(a: ActiveDanmaku): boolean {
    return isActiveDanmakuPinned(a.activeUid, this.pinnedActiveUid, a.item.id, this.pinnedItemId);
  }

  private onBridgePinnedChange(item: DanmakuItem | null): void {
    if (item === null) {
      const wasPinned: boolean = this.pinnedActiveUid > 0 || this.pinnedItemId !== '';
      this.clearPinnedState();
      if (wasPinned && this.mounted && this.dmEnabled && this.canvasW > 0 && this.canvasH > 0) {
        this.renderCurrentFrame();
      }
      return;
    }
    let matched: ActiveDanmaku | null = null;
    if (this.lastHitActiveUid > 0 && this.lastHitItem === item) {
      for (let i = this.active.length - 1; i >= 0; i--) {
        if (this.active[i].activeUid === this.lastHitActiveUid) {
          matched = this.active[i];
          break;
        }
      }
    }
    if (matched === null) {
      for (let i = this.active.length - 1; i >= 0; i--) {
        if (this.active[i].item === item) {
          matched = this.active[i];
          break;
        }
      }
    }
    if (matched === null && item.id !== '') {
      for (let i = this.active.length - 1; i >= 0; i--) {
        if (this.active[i].item.id === item.id) {
          matched = this.active[i];
          break;
        }
      }
    }
    if (matched !== null) {
      this.pinnedActiveUid = matched.activeUid;
      this.pinnedItemId = item.id;
      const nowMs: number = this.isLive ? this.liveClockMs : this.effectiveCurrentMs();
      this.pinnedFixedElapsedMs = matched.speedPxPerSec <= 0
        ? computePickedDanmakuFixedElapsedMs(nowMs, matched.spawnedAtMs, matched.durationMs)
        : 0;
    } else {
      this.pinnedActiveUid = -1;
      this.pinnedItemId = item.id;
      this.pinnedFixedElapsedMs = 0;
    }
    if (this.mounted && this.dmEnabled && this.canvasW > 0 && this.canvasH > 0) {
      this.renderCurrentFrame();
    }
  }

  private findDanmakuMatchAt(tapX: number, tapY: number): DanmakuHitMatch | null {
    if (!this.dmEnabled || this.active.length === 0) {
      return null;
    }
    for (let i = this.active.length - 1; i >= 0; i--) {
      const a: ActiveDanmaku = this.active[i];
      const useStickerBox: boolean = a.isSticker && a.stickerUrl !== '' &&
        a.stickerH > 0 && this.emoteCache.has(a.stickerUrl);
      const boxTop: number = useStickerBox
        ? Math.max(2, Math.min(this.canvasH - a.stickerH - 2, a.y))
        : a.y;
      const boxH: number = useStickerBox ? a.stickerH : a.fontPx;
      const hitTopY: number = boxTop - 8;
      const hitBotY: number = boxTop + boxH + 10;
      if (tapX >= a.x - 10 && tapX <= a.x + a.width + 14 && tapY >= hitTopY && tapY <= hitBotY) {
        this.lastHitActiveUid = a.activeUid;
        this.lastHitItem = a.item;
        const padX: number = useStickerBox ? 7 : 8;
        const padY: number = useStickerBox ? 4 : 3;
        const pillW: number = Math.max(28, a.width + (useStickerBox ? (padX * 2 - 4) : (padX * 2 - 6)));
        const pillH: number = useStickerBox ? (a.stickerH + padY * 2) : (a.fontPx + padY * 2 + 2);
        return {
          item: a.item,
          x: a.x - padX,
          y: boxTop - padY,
          width: pillW,
          height: pillH
        };
      }
    }
    return null;
  }

  private onBridgeItemsChange(nextItems: DanmakuItem[]): void {
    this.liveItems = nextItems;
    if (this.isLive) {
      return;
    }
    if (this.liveItems.length === 0) {
      this.cursorIdx = 0;
      this.updateLoopState();
      return;
    }
    const curMs: number = this.effectiveCurrentMs();
    if (this.active.length === 0) {
      this.lastVideoMs = curMs;
    }
    this.cursorIdx = this.findStartIndex(Math.max(0, curMs - 150));
    this.syncRestartAttempts = 0;
    this.updateLoopState();
  }

  private onBridgeSpeedChange(speed: number): void {
    const clean: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    if (Math.abs(clean - this.livePlaybackSpeed) < 0.001) {
      return;
    }
    this.livePlaybackSpeed = clean;
    if (this.isLive || this.active.length === 0 || this.canvasW <= 0) {
      return;
    }
    // 仅重算滚动弹幕横向速度，免去 measureText/屏蔽遍历/同步重绘，消除长按倍速瞬时主线程卡顿
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (a.speedPxPerSec > 0) {
        a.speedPxPerSec = this.computeScrollSpeed(a.width);
      }
    }
  }

  private onPlayingChange(): void {
    if (!this.isPlaying) {
      const target: number = this.resolveTargetControlsAvoid();
      if (Math.abs(this.animatedTopControlsAvoid - target) > 0.01) {
        this.animatedTopControlsAvoid = target;
        if (this.mounted && this.dmEnabled && this.canvasW > 0 && this.canvasH > 0 && this.active.length > 0) {
          this.relayoutActive(false);
          this.renderCurrentFrame();
        }
      }
    }
    this.syncRestartAttempts = 0;
    this.updateLoopState();
  }

  private onTopControlsAvoidChange(): void {
    if (!this.mounted) {
      return;
    }
    const target: number = this.resolveTargetControlsAvoid();
    if (!this.dmEnabled || this.canvasW <= 0 || this.canvasH <= 0 || this.active.length === 0) {
      this.animatedTopControlsAvoid = target;
      return;
    }
    if (this.pausedForTransition) {
      this.animatedTopControlsAvoid = target;
      this.needsRelayoutAfterTransition = true;
      return;
    }
    if (!this.isPlaying) {
      this.animatedTopControlsAvoid = target;
      this.relayoutActive(false);
      this.renderCurrentFrame();
      return;
    }
    this.pruneOverflowLanesForTargetAvoid();
    this.updateLoopState();
  }

  private onAppBackgroundChange(): void {
    if (!this.mounted || this.allowInBackground) {
      return;
    }
    if (this.appInBackground) {
      this.clearSyncWatchdog();
      this.clearBgFallbackTimer();
      this.syncRunning = false;
      this.framesSinceSyncStart = 0;
      this.lastFrameNs = 0;
      if (this.sync !== null) {
        try {
          this.sync.stop();
        } catch (_e) {
        }
      }
      return;
    }
    this.syncRestartAttempts = 0;
    if (!this.isLive) {
      const curMs: number = this.effectiveCurrentMs();
      this.cursorIdx = this.findStartIndex(Math.max(0, curMs - 150));
      this.lastVideoMs = curMs;
    }
    if (!this.isPlaying && this.dmEnabled && this.canvasReady && this.active.length > 0 && this.canvasW > 0 && this.canvasH > 0) {
      this.renderCurrentFrame();
    }
    this.updateLoopState(true);
  }

  private onTransitionPauseChange(): void {
    if (!this.mounted) {
      return;
    }
    if (this.pausedForTransition) {
      this.clearSyncWatchdog();
      this.syncRunning = false;
      this.framesSinceSyncStart = 0;
      if (this.sync !== null) {
        try {
          this.sync.stop();
        } catch (_e) {
        }
      }
      this.lastFrameNs = 0;
      return;
    }
    if (this.needsRelayoutAfterTransition && this.dmEnabled && this.canvasW > 0 && this.canvasH > 0) {
      this.needsRelayoutAfterTransition = false;
      this.animatedTopControlsAvoid = this.resolveTargetControlsAvoid();
      this.lastStyleFingerprint = this.computeStyleFingerprint();
      const nextGlyphFp: string = this.computeGlyphFingerprint();
      const rebuildSprites: boolean = shouldRebuildDanmakuSpritesOnStyleChange(this.lastGlyphFingerprint, nextGlyphFp);
      this.lastGlyphFingerprint = nextGlyphFp;
      if (this.active.length > 0) {
        this.spritesBuiltThisFrame = 0;
        this.relayoutActive(rebuildSprites);
        this.renderCurrentFrame();
      }
    }
    this.syncRestartAttempts = 0;
    this.updateLoopState(true);
  }

  private onEnabledChange(): void {
    if (!this.dmEnabled) {
      this.releaseAllActiveSprites();
      this.active = [];
      this.pendingLive = [];
      this.clearPinnedState();
      this.spawnedIds.clear();
      this.clearCanvas();
    }
    this.updateLoopState();
  }

  private onSeekRevision(): void {
    const curMs: number = this.effectiveCurrentMs();
    this.releaseAllActiveSprites();
    this.active = [];
    this.clearPinnedState();
    this.recentTexts.clear();
    this.recentCounts.clear();
    this.spawnedIds.clear();
    this.cursorIdx = this.findStartIndex(curMs);
    this.lastVideoMs = curMs;
    this.clearCanvas();
    this.updateLoopState();
  }

  private onStyleChanged(): void {
    if (!this.mounted || !this.dmEnabled || this.canvasW <= 0 || this.canvasH <= 0) {
      return;
    }
    const nextFp: string = this.computeStyleFingerprint();
    if (nextFp === this.lastStyleFingerprint) {
      return;
    }
    this.lastStyleFingerprint = nextFp;
    if (this.pausedForTransition) {
      this.needsRelayoutAfterTransition = true;
      return;
    }
    const nextGlyphFp: string = this.computeGlyphFingerprint();
    const rebuildSprites: boolean = shouldRebuildDanmakuSpritesOnStyleChange(this.lastGlyphFingerprint, nextGlyphFp);
    this.lastGlyphFingerprint = nextGlyphFp;
    this.spritesBuiltThisFrame = 0;
    this.relayoutActive(rebuildSprites);
    this.renderCurrentFrame();
  }

  private relayoutActive(rebuildSprites: boolean = true): void {
    if (this.active.length === 0 || this.canvasW <= 0 || this.canvasH <= 0) {
      return;
    }
    const baseFont: number = this.currentBaseFont();
    const lineHeight: number = this.currentLineHeight(baseFont);
    const maxLanes: number = this.currentMaxLanes(lineHeight);
    const kept: ActiveDanmaku[] = [];
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (!a.item.isSelf && this.isBlocked(a.item)) {
        this.releaseActiveSprite(a);
        continue;
      }
      if (a.item.mode !== 4 && a.lane >= maxLanes) {
        this.releaseActiveSprite(a);
        continue;
      }
      if (a.item.mode === 4 && a.lane >= Math.min(maxLanes, 4)) {
        this.releaseActiveSprite(a);
        continue;
      }
      if (rebuildSprites) {
        const nextBaseFont: number = a.item.fontSize <= 18 ? Math.max(8, baseFont - 2) : baseFont;
        a.baseFontPx = nextBaseFont;
        a.fontPx = this.computeScaledFontPx(nextBaseFont, a.mergeCount);
        if (a.isSticker && a.stickerUrl !== '') {
          const sz: LiveStickerDisplaySize = computeLiveOverlayStickerSize(
            a.item.stickerUnique ?? '',
            a.item.stickerWidth ?? 0,
            a.item.stickerHeight ?? 0,
            nextBaseFont
          );
          a.stickerW = sz.widthVp;
          a.stickerH = sz.heightVp;
          a.stickerPrefix = this.formatStickerPrefix(a.item);
          this.ctx.font = danmakuFontString(this.fontWeightMode, a.fontPx, this.fontFamily);
          const prefW: number = a.stickerPrefix !== '' ? this.ctx.measureText(a.stickerPrefix).width : 0;
          a.width = Math.max(28, prefW + a.stickerW + 8);
        } else {
          a.baseText = this.formatBaseText(a.item);
          a.displayText = (this.mergeDup && a.mergeCount > 1) ? (a.baseText + ' ×' + a.mergeCount) : a.baseText;
          a.inlineSegments = this.buildInlineSegments(a.item);
          if (a.inlineSegments !== null) {
            a.width = this.measureInlineSegmentsWidth(a.inlineSegments, a.fontPx);
          } else {
            this.ctx.font = danmakuFontString(this.fontWeightMode, a.fontPx, this.fontFamily);
            a.width = Math.max(28, this.ctx.measureText(a.displayText).width + 8);
          }
        }
        this.releaseActiveSprite(a);
        if (canBuildDanmakuSpriteInFrame(this.spritesBuiltThisFrame)) {
          this.buildDanmakuSprite(a);
        }
      }
      a.y = this.computeLaneY(a.item.mode, a.lane, lineHeight, a.fontPx);
      if (a.speedPxPerSec > 0) {
        a.speedPxPerSec = this.computeScrollSpeed(a.width);
      } else {
        a.x = Math.max(8, (this.canvasW - a.width) * 0.5);
      }
      kept.push(a);
    }
    this.active = kept;
  }

  private shouldRunSyncNow(): boolean {
    return shouldRunDanmakuDisplaySync(
      this.isPlaying,
      this.dmEnabled,
      this.pausedForTransition,
      this.isLive,
      this.liveItems.length,
      this.pendingLive.length,
      this.active.length,
      this.canvasDirty,
      this.isBackgroundPaused()
    );
  }

  private updateLoopState(forceRestart: boolean = false): void {
    if (!this.mounted) {
      return;
    }
    const wantRun: boolean = this.shouldRunSyncNow();
    if (wantRun) {
      if (this.sync === null) {
        this.createDisplaySync();
      }
      if (this.sync === null) {
        return;
      }
      if (!this.syncRunning || forceRestart) {
        if (this.syncRunning) {
          try {
            this.sync.stop();
          } catch (_se) {
          }
        }
        this.lastFrameNs = 0;
        this.framesSinceSyncStart = 0;
        this.syncRunning = true;
        const targetSync: displaySync.DisplaySync = this.sync;
        // 鸿蒙官方要求：异步回调（网络/WS/AVPlayer/定时器）调用 DisplaySync.start() 必须绑定到有效 UIContext，
        // 否则会静默绑定到错误上下文导致 on('frame') 永久不触发（弹幕失灵）。
        this.runInUiContext(() => {
          if (!this.mounted || this.sync !== targetSync || !this.syncRunning) {
            return;
          }
          try {
            targetSync.start();
          } catch (_e) {
            this.syncRunning = false;
          }
        });
        if (this.syncRunning) {
          this.armSyncWatchdog();
        }
      }
    } else {
      this.clearSyncWatchdog();
      this.clearBgFallbackTimer();
      if (this.syncRunning) {
        this.syncRunning = false;
        this.framesSinceSyncStart = 0;
        this.lastFrameNs = 0;
        if (this.sync !== null) {
          try {
            this.sync.stop();
          } catch (_se2) {
          }
        }
      }
    }
  }

  private findStartIndex(targetMs: number): number {
    let lo: number = 0;
    let hi: number = this.liveItems.length;
    while (lo < hi) {
      const mid: number = (lo + hi) >>> 1;
      if (this.liveItems[mid].progressMs < targetMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  private clearCanvas(): void {
    if (this.canvasW > 0 && this.canvasH > 0 && this.canvasDirty) {
      this.ctx.clearRect(0, 0, this.canvasW, this.canvasH);
      this.canvasDirty = false;
    }
    this.lastDirtyMinY = 0;
    this.lastDirtyMaxY = 0;
  }

  private isBlocked(item: DanmakuItem): boolean {
    if (item.isSelf === true) {
      return false;
    }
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
    if (!this.isLive && this.minWeight > 0 && item.weight > 0 && item.weight < this.minWeight) {
      return true;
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
    if (!this.mergeDup || !this.mergeScaleOn || count < Math.max(2, this.mergeThreshold)) {
      return baseFontPx;
    }
    const extra: number = count - Math.max(2, this.mergeThreshold) + 1;
    const rate: number = Math.max(0.05, Math.min(0.6, this.mergeRate));
    const scale: number = Math.min(1.7, 1 + Math.log2(extra + 1) * rate);
    return Math.round(baseFontPx * scale);
  }

  private onFrame(timestampNs: number, fromFallback: boolean = false): void {
    this.spritesBuiltThisFrame = 0;
    if (!fromFallback) {
      this.framesSinceSyncStart += 1;
      if (this.bgFallbackTimer >= 0) {
        this.clearBgFallbackTimer();
      }
      if (this.syncWatchdogTimer >= 0) {
        this.clearSyncWatchdog();
      }
      if (this.syncRestartAttempts > 0) {
        this.syncRestartAttempts = 0;
      }
      if (this.allowInBackground && this.pipDriverLogged !== 'displaySync') {
        this.pipDriverLogged = 'displaySync';
        DiagLog.record('DM', 'pip_dm_driver=displaySync canvas=' + Math.round(this.canvasW) + 'x' + Math.round(this.canvasH) +
          ' items=' + String(this.liveItems.length));
      }
    } else if (this.allowInBackground && this.pipDriverLogged !== 'timer') {
      this.pipDriverLogged = 'timer';
      DiagLog.record('DM', 'pip_dm_driver=timer canvas=' + Math.round(this.canvasW) + 'x' + Math.round(this.canvasH) +
        ' items=' + String(this.liveItems.length));
    }
    if (this.pausedForTransition || this.isBackgroundPaused() || !this.dmEnabled || !this.isPlaying || this.canvasW <= 0 || this.canvasH <= 0) {
      return;
    }
    let dtSec: number = 0.016;
    if (this.lastFrameNs > 0 && timestampNs > this.lastFrameNs) {
      dtSec = Math.min(0.05, (timestampNs - this.lastFrameNs) / 1000000000);
    }
    this.lastFrameNs = timestampNs;

    const targetAvoid: number = this.resolveTargetControlsAvoid();
    if (Math.abs(this.animatedTopControlsAvoid - targetAvoid) > 0.01) {
      this.animatedTopControlsAvoid = stepSmoothTopControlsAvoid(
        this.animatedTopControlsAvoid,
        targetAvoid,
        dtSec,
        this.active.length === 0
      );
      this.repositionActiveLanesY();
    }

    if (this.isLive) {
      this.liveClockMs += dtSec * 1000;
      if (this.pendingLive.length === 0 && this.active.length === 0 && !this.canvasDirty) {
        this.updateLoopState();
        return;
      }
      this.spawnPendingLive(this.liveClockMs);
      this.stepAndRender(dtSec, this.liveClockMs);
      if (this.pendingLive.length === 0 && this.active.length === 0 && !this.canvasDirty) {
        this.updateLoopState();
      }
      return;
    }

    const curMs: number = this.effectiveCurrentMs();
    const jumpAct: DanmakuTimeJumpAction = decideDanmakuTimeJump(curMs, this.lastVideoMs, this.livePlaybackSpeed);
    if (jumpAct === 'clear_all') {
      this.releaseAllActiveSprites();
      this.active = [];
      this.clearPinnedState();
      this.recentTexts.clear();
      this.recentCounts.clear();
      this.spawnedIds.clear();
      this.cursorIdx = this.findStartIndex(curMs);
    } else if (jumpAct === 'rewind_reset_ids') {
      this.recentTexts.clear();
      this.recentCounts.clear();
      this.spawnedIds.clear();
      this.cursorIdx = this.findStartIndex(curMs);
    }
    this.lastVideoMs = curMs;

    this.spawnDueDanmakus(curMs);
    this.stepAndRender(dtSec, curMs);
    if (this.liveItems.length === 0 && this.active.length === 0 && !this.canvasDirty) {
      this.updateLoopState();
    }
  }

  private spawnPendingLive(nowMs: number): void {
    if (this.pendingLive.length === 0) {
      return;
    }
    const baseFont: number = this.currentBaseFont();
    const lineHeight: number = this.currentLineHeight(baseFont);
    const maxLanes: number = this.currentMaxLanes(lineHeight);
    const spec: DensitySpec = this.densitySpec();

    let spawnedThisFrame: number = 0;
    while (this.pendingLive.length > 0 && spawnedThisFrame < spec.maxPerFrame) {
      const item: DanmakuItem | undefined = this.pendingLive.shift();
      if (item === undefined) {
        break;
      }
      if (this.spawnSingleDanmaku(item, nowMs, baseFont, lineHeight, maxLanes, item.isSelf === true)) {
        spawnedThisFrame++;
      }
    }
  }

  private spawnDueDanmakus(curMs: number): void {
    if (this.liveItems.length === 0) {
      return;
    }
    const baseFont: number = this.currentBaseFont();
    const lineHeight: number = this.currentLineHeight(baseFont);
    const maxLanes: number = this.currentMaxLanes(lineHeight);
    const spec: DensitySpec = this.densitySpec();
    const staleWindowMs: number = Math.max(1200, Math.round(1100 * Math.max(1.0, this.livePlaybackSpeed)));

    let spawnedThisFrame: number = 0;
    while (this.cursorIdx < this.liveItems.length && spawnedThisFrame < spec.maxPerFrame) {
      const item: DanmakuItem = this.liveItems[this.cursorIdx];
      if (item.progressMs > curMs + 120) {
        break;
      }
      this.cursorIdx++;
      if (curMs - item.progressMs > staleWindowMs) {
        continue;
      }
      if (item.id !== '' && this.spawnedIds.has(item.id)) {
        continue;
      }
      this.rememberSpawnedId(item.id);
      if (this.spawnSingleDanmaku(item, curMs, baseFont, lineHeight, maxLanes, item.isSelf === true)) {
        spawnedThisFrame++;
      }
    }
  }

  private spawnSingleDanmaku(
    item: DanmakuItem,
    nowMs: number,
    baseFont: number,
    lineHeight: number,
    maxLanes: number,
    forceSpawn: boolean = false
  ): boolean {
    if (!forceSpawn && this.isBlocked(item)) {
      return false;
    }

    const isSticker: boolean = this.isLive && item.dmType === 1 &&
      item.stickerUrl !== undefined && item.stickerUrl !== '';

    // Pakku 风格 6 秒滑窗相似弹幕合并 + 重复次数字号平滑缩放（自己刚发的弹幕与直播贴纸直接独立展示）
    const normKey: string = isSticker ? '' : normalizePakkuKey(item.content);
    if (!forceSpawn && !isSticker && this.mergeDup && normKey !== '') {
      const lastAt: number | undefined = this.recentTexts.get(normKey);
      if (lastAt !== undefined && Math.abs(nowMs - lastAt) < 6000) {
        const prevCnt: number = this.recentCounts.get(normKey) ?? 1;
        const nextCnt: number = prevCnt + 1;
        this.recentCounts.set(normKey, nextCnt);
        this.recentTexts.set(normKey, nowMs);
        for (let j = this.active.length - 1; j >= 0; j--) {
          if (this.active[j].normKey === normKey && !this.active[j].isSticker && !this.isActivePinned(this.active[j])) {
            this.active[j].mergeCount = nextCnt;
            this.active[j].displayText = this.active[j].baseText + ' ×' + nextCnt;
            const nextFont: number = this.computeScaledFontPx(this.active[j].baseFontPx, nextCnt);
            this.active[j].fontPx = nextFont;
            if (this.active[j].inlineSegments !== null) {
              this.active[j].width = this.measureInlineSegmentsWidth(this.active[j].inlineSegments!, nextFont) +
                this.ctx.measureText(' ×' + nextCnt).width;
            } else {
              this.ctx.font = danmakuFontString(this.fontWeightMode, nextFont, this.fontFamily);
              this.active[j].width = Math.max(28, this.ctx.measureText(this.active[j].displayText).width + 10);
              this.releaseActiveSprite(this.active[j]);
              if (canBuildDanmakuSpriteInFrame(this.spritesBuiltThisFrame)) {
                this.buildDanmakuSprite(this.active[j]);
              }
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

    const spec: DensitySpec = this.densitySpec();
    if (!forceSpawn && this.active.length >= spec.maxActive) {
      return false;
    }

    const fontPx: number = item.fontSize <= 18 ? Math.max(8, baseFont - 2) : baseFont;
    const baseText: string = this.formatBaseText(item);
    let stickerUrl: string = '';
    let stickerW: number = 0;
    let stickerH: number = 0;
    let stickerPrefix: string = '';
    let inlineSegments: LiveTextSegment[] | null = null;
    let measuredW: number = 28;
    if (isSticker && item.stickerUrl !== undefined) {
      stickerUrl = item.stickerUrl;
      this.ensureEmotePixelMap(stickerUrl);
      const sz: LiveStickerDisplaySize = computeLiveOverlayStickerSize(
        item.stickerUnique ?? '',
        item.stickerWidth ?? 0,
        item.stickerHeight ?? 0,
        fontPx
      );
      stickerW = sz.widthVp;
      stickerH = sz.heightVp;
      stickerPrefix = this.formatStickerPrefix(item);
      this.ctx.font = danmakuFontString(this.fontWeightMode, fontPx, this.fontFamily);
      const prefW: number = stickerPrefix !== '' ? this.ctx.measureText(stickerPrefix).width : 0;
      measuredW = Math.max(28, prefW + stickerW + 8);
    } else {
      inlineSegments = this.buildInlineSegments(item);
      if (inlineSegments !== null) {
        measuredW = this.measureInlineSegmentsWidth(inlineSegments, fontPx);
      } else {
        this.ctx.font = danmakuFontString(this.fontWeightMode, fontPx, this.fontFamily);
        measuredW = Math.max(28, this.ctx.measureText(baseText).width + 8);
      }
    }

    if (item.mode === 4 || item.mode === 5) {
      let lane: number = this.pickFixedLane(item.mode, maxLanes);
      if (lane < 0) {
        if (!forceSpawn) {
          return false;
        }
        lane = 0;
      }
      const y: number = this.computeLaneY(item.mode, lane, lineHeight, fontPx);
      const uid: number = this.nextActiveUid++;
      const fixedEntry: ActiveDanmaku = {
        activeUid: uid,
        item: item,
        normKey: normKey,
        baseText: baseText,
        displayText: baseText,
        mergeCount: 1,
        lane: lane,
        x: Math.max(8, (this.canvasW - measuredW) * 0.5),
        y: y,
        width: measuredW,
        speedPxPerSec: 0,
        spawnedAtMs: nowMs,
        durationMs: 3600,
        baseFontPx: fontPx,
        fontPx: fontPx,
        isSticker: isSticker,
        stickerUrl: stickerUrl,
        stickerW: stickerW,
        stickerH: stickerH,
        stickerPrefix: stickerPrefix,
        inlineSegments: inlineSegments
      };
      if (canBuildDanmakuSpriteInFrame(this.spritesBuiltThisFrame)) {
        this.buildDanmakuSprite(fixedEntry);
      }
      this.active.push(fixedEntry);
      return true;
    }
    const speed: number = this.computeScrollSpeed(measuredW);
    let lane: number = this.pickScrollLane(maxLanes, speed, spec.gapPx);
    if (lane < 0) {
      if (!forceSpawn) {
        return false;
      }
      lane = 0;
    }
    const uid: number = this.nextActiveUid++;
    const scrollEntry: ActiveDanmaku = {
      activeUid: uid,
      item: item,
      normKey: normKey,
      baseText: baseText,
      displayText: baseText,
      mergeCount: 1,
      lane: lane,
      x: this.canvasW + 8,
      y: this.computeLaneY(1, lane, lineHeight, fontPx),
      width: measuredW,
      speedPxPerSec: speed,
      spawnedAtMs: nowMs,
      durationMs: 11000,
      baseFontPx: fontPx,
      fontPx: fontPx,
      isSticker: isSticker,
      stickerUrl: stickerUrl,
      stickerW: stickerW,
      stickerH: stickerH,
      stickerPrefix: stickerPrefix,
      inlineSegments: inlineSegments
    };
    if (canBuildDanmakuSpriteInFrame(this.spritesBuiltThisFrame)) {
      this.buildDanmakuSprite(scrollEntry);
    }
    this.active.push(scrollEntry);
    return true;
  }

  private pickScrollLane(maxLanes: number, speed: number, gapPx: number): number {
    for (let lane = 0; lane < maxLanes; lane++) {
      let conflict: boolean = false;
      for (let i = 0; i < this.active.length; i++) {
        const a: ActiveDanmaku = this.active[i];
        if (a.speedPxPerSec <= 0 || a.lane !== lane) {
          continue;
        }
        if (this.isActivePinned(a) && (a.x + a.width) > 0) {
          conflict = true;
          break;
        }
        const tailX: number = a.x + a.width + gapPx;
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

  private drawPinnedDanmakuBackdrop(x: number, y: number, w: number, h: number, radius: number): void {
    this.ctx.save();
    traceRoundedRect(this.ctx, x, y, w, h, radius);
    this.ctx.fillStyle = 'rgba(17,24,39,0.72)';
    this.ctx.fill();
    this.ctx.lineWidth = 1.4;
    this.ctx.strokeStyle = 'rgba(251,114,153,0.92)';
    this.ctx.stroke();
    this.ctx.restore();
  }

  private drawActiveDanmaku(a: ActiveDanmaku, isPinned: boolean): void {
    if (a.isSticker && a.stickerUrl !== '') {
      const pm: image.PixelMap | undefined = this.emoteCache.get(a.stickerUrl);
      if (pm !== undefined) {
        const drawY: number = Math.max(2, Math.min(this.canvasH - a.stickerH - 2, a.y));
        let imgX: number = a.x;
        if (isPinned) {
          const padX: number = 7;
          const padY: number = 4;
          this.drawPinnedDanmakuBackdrop(a.x - padX, drawY - padY, a.width + padX * 2 - 4, a.stickerH + padY * 2, 10);
        } else if (a.item.isSelf === true) {
          const padX: number = 5;
          const padY: number = 3;
          this.ctx.save();
          traceRoundedRect(this.ctx, a.x - padX, drawY - padY, a.width + padX * 2 - 4, a.stickerH + padY * 2, 10);
          this.ctx.fillStyle = 'rgba(0,0,0,0.30)';
          this.ctx.fill();
          this.ctx.lineWidth = 1.1;
          this.ctx.strokeStyle = 'rgba(255,255,255,0.82)';
          this.ctx.stroke();
          this.ctx.restore();
        }
        if (a.stickerPrefix !== '') {
          const textY: number = drawY + Math.max(0, (a.stickerH - a.fontPx) * 0.5);
          renderStyledDanmakuText(
            this.ctx,
            a.stickerPrefix,
            imgX,
            textY,
            a.fontPx,
            a.item.colorHex,
            this.strokeStyle,
            this.strokeWidth,
            this.fontWeightMode,
            this.uniformWhite,
            false,
            a.width,
            this.fontFamily
          );
          this.ctx.font = danmakuFontString(this.fontWeightMode, a.fontPx, this.fontFamily);
          imgX += this.ctx.measureText(a.stickerPrefix).width;
        }
        try {
          this.ctx.drawImage(pm, imgX, drawY, a.stickerW, a.stickerH);
        } catch (_de) {
        }
      } else if (this.emoteFailed.has(a.stickerUrl) && this.isReadableStickerFallback(a.displayText)) {
        if (isPinned) {
          const padX: number = 8;
          const padY: number = 3;
          const pillW: number = Math.max(28, a.width + padX * 2 - 6);
          const pillH: number = a.fontPx + padY * 2 + 2;
          this.drawPinnedDanmakuBackdrop(a.x - padX, a.y - padY, pillW, pillH, pillH * 0.5);
        }
        renderStyledDanmakuText(
          this.ctx,
          a.displayText,
          a.x,
          a.y,
          a.fontPx,
          a.item.colorHex,
          this.strokeStyle,
          this.strokeWidth,
          this.fontWeightMode,
          this.uniformWhite,
          !isPinned && a.item.isSelf === true,
          a.width,
          this.fontFamily
        );
      }
      return;
    }

    if (a.inlineSegments !== null) {
      if (isPinned) {
        const padX: number = 8;
        const padY: number = 3;
        const pillW: number = Math.max(28, a.width + padX * 2 - 6);
        const pillH: number = a.fontPx + padY * 2 + 2;
        this.drawPinnedDanmakuBackdrop(a.x - padX, a.y - padY, pillW, pillH, pillH * 0.5);
      } else if (a.item.isSelf === true) {
        const padX: number = 6;
        const padY: number = 2;
        const pillW: number = Math.max(24, a.width + padX * 2 - 8);
        const pillH: number = a.fontPx + padY * 2 + 2;
        this.ctx.save();
        traceRoundedRect(this.ctx, a.x - padX, a.y - padY, pillW, pillH, pillH * 0.5);
        this.ctx.fillStyle = 'rgba(0,0,0,0.34)';
        this.ctx.fill();
        this.ctx.lineWidth = 1.1;
        this.ctx.strokeStyle = 'rgba(255,255,255,0.82)';
        this.ctx.stroke();
        this.ctx.restore();
      }
      const iconSize: number = Math.round(a.fontPx * 1.32);
      const iconY: number = a.y - Math.round((iconSize - a.fontPx) * 0.45);
      let curX: number = a.x;
      for (let s = 0; s < a.inlineSegments.length; s++) {
        const seg: LiveTextSegment = a.inlineSegments[s];
        if (seg.isEmote && seg.url !== '') {
          const pm: image.PixelMap | undefined = this.emoteCache.get(seg.url);
          if (pm !== undefined) {
            try {
              this.ctx.drawImage(pm, curX + 1, iconY, iconSize, iconSize);
            } catch (_de) {
            }
            curX += iconSize + 3;
          } else if (this.emoteFailed.has(seg.url)) {
            renderStyledDanmakuText(
              this.ctx,
              seg.text,
              curX,
              a.y,
              a.fontPx,
              a.item.colorHex,
              this.strokeStyle,
              this.strokeWidth,
              this.fontWeightMode,
              this.uniformWhite,
              false,
              a.width,
              this.fontFamily
            );
            this.ctx.font = danmakuFontString(this.fontWeightMode, a.fontPx, this.fontFamily);
            curX += this.ctx.measureText(seg.text).width;
          } else {
            curX += iconSize + 3;
          }
        } else if (seg.text !== '') {
          renderStyledDanmakuText(
            this.ctx,
            seg.text,
            curX,
            a.y,
            a.fontPx,
            a.item.colorHex,
            this.strokeStyle,
            this.strokeWidth,
            this.fontWeightMode,
            this.uniformWhite,
            false,
            a.width,
            this.fontFamily
          );
          this.ctx.font = danmakuFontString(this.fontWeightMode, a.fontPx, this.fontFamily);
          curX += this.ctx.measureText(seg.text).width;
        }
      }
      if (this.mergeDup && a.mergeCount > 1) {
        const suffix: string = ' ×' + a.mergeCount;
        renderStyledDanmakuText(
          this.ctx,
          suffix,
          curX,
          a.y,
          a.fontPx,
          a.item.colorHex,
          this.strokeStyle,
          this.strokeWidth,
          this.fontWeightMode,
          this.uniformWhite,
          false,
          a.width,
          this.fontFamily
        );
      }
      return;
    }

    if (isPinned) {
      const padX: number = 8;
      const padY: number = 3;
      const pillW: number = Math.max(28, a.width + padX * 2 - 6);
      const pillH: number = a.fontPx + padY * 2 + 2;
      this.drawPinnedDanmakuBackdrop(a.x - padX, a.y - padY, pillW, pillH, pillH * 0.5);
    } else {
      if ((a.sprite === undefined || a.sprite === null) && canBuildDanmakuSpriteInFrame(this.spritesBuiltThisFrame)) {
        this.buildDanmakuSprite(a);
      }
      if (a.sprite !== undefined && a.sprite !== null && a.spriteForSelf === (a.item.isSelf === true)) {
        const spX: number = a.x - (a.spritePadX ?? 0);
        const spY: number = Math.round(a.y - (a.spritePadY ?? 0));
        const spW: number = a.spriteW ?? a.width;
        const spH: number = a.spriteH ?? (a.fontPx + 8);
        try {
          this.ctx.drawImage(a.sprite, spX, spY, spW, spH);
          return;
        } catch (_be) {
          this.releaseActiveSprite(a);
        }
      }
    }

    renderStyledDanmakuText(
      this.ctx,
      a.displayText,
      a.x,
      a.y,
      a.fontPx,
      a.item.colorHex,
      this.strokeStyle,
      this.strokeWidth,
      this.fontWeightMode,
      this.uniformWhite,
      !isPinned && a.item.isSelf === true,
      a.width,
      this.fontFamily
    );
  }

  private renderCurrentFrame(): void {
    if (this.canvasW <= 0 || this.canvasH <= 0) {
      return;
    }
    if (!this.dmEnabled || this.active.length === 0) {
      if (this.canvasDirty) {
        const clearBand: DanmakuDirtyBand = resolveDanmakuDirtyBand(
          this.canvasH,
          0,
          0,
          this.lastDirtyMinY,
          this.lastDirtyMaxY
        );
        this.ctx.clearRect(0, clearBand.y, this.canvasW, clearBand.h);
        this.canvasDirty = false;
      }
      this.lastDirtyMinY = 0;
      this.lastDirtyMaxY = 0;
      return;
    }
    let curMinY: number = this.canvasH;
    let curMaxY: number = 0;
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      const padY: number = a.spritePadY !== undefined ? a.spritePadY : 8;
      const topY: number = a.y - padY;
      const itemH: number = a.isSticker && a.stickerH > 0
        ? (a.stickerH + 12)
        : (a.spriteH !== undefined ? a.spriteH : (a.fontPx * 1.45 + padY * 2));
      const botY: number = topY + itemH;
      if (topY < curMinY) {
        curMinY = topY;
      }
      if (botY > curMaxY) {
        curMaxY = botY;
      }
    }
    const band: DanmakuDirtyBand = resolveDanmakuDirtyBand(
      this.canvasH,
      curMinY,
      curMaxY,
      this.lastDirtyMinY,
      this.lastDirtyMaxY
    );
    this.ctx.clearRect(0, band.y, this.canvasW, band.h);
    this.lastDirtyMinY = curMinY;
    this.lastDirtyMaxY = curMaxY;
    this.canvasDirty = true;
    const baseAlpha: number = Math.max(0.15, Math.min(1.0, Number.isFinite(this.opacityLevel) ? this.opacityLevel : 0.85));
    this.ctx.globalAlpha = baseAlpha;
    let pinnedEntry: ActiveDanmaku | null = null;
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      if (this.isActivePinned(a)) {
        pinnedEntry = a;
        continue;
      }
      this.drawActiveDanmaku(a, false);
    }
    if (pinnedEntry !== null) {
      this.ctx.globalAlpha = 1.0;
      this.drawActiveDanmaku(pinnedEntry, true);
      this.ctx.globalAlpha = baseAlpha;
    }
  }

  /**
   * 转场/竖屏展开合成期画布尺寸变化会清空系统 Canvas 缓冲：
   * 不新建精灵、不 measureText，仅把已冻结精灵按冻结帧尺寸零重排回绘一次，
   * 过渡落定后再由 needsRelayoutAfterTransition 统一重排，杜绝切换瞬间整屏弹幕闪烁消失。
   */
  private repaintFrozenDanmakuDuringTransition(): void {
    if (this.dmEnabled && this.canvasW > 0 && this.canvasH > 0 && this.active.length > 0) {
      this.spritesBuiltThisFrame = 999;
      this.renderCurrentFrame();
    }
  }

  private stepAndRender(dtSec: number, clockMs: number): void {
    let writeIdx: number = 0;
    for (let i = 0; i < this.active.length; i++) {
      const a: ActiveDanmaku = this.active[i];
      const step: DanmakuMotionStepResult = stepDanmakuMotion({
        isPinned: this.isActivePinned(a),
        x: a.x,
        width: a.width,
        speedPxPerSec: a.speedPxPerSec,
        dtSec: dtSec,
        clockMs: clockMs,
        spawnedAtMs: a.spawnedAtMs,
        durationMs: a.durationMs,
        pinnedFixedElapsedMs: this.pinnedFixedElapsedMs
      });
      if (!step.alive) {
        this.releaseActiveSprite(a);
        continue;
      }
      a.x = step.nextX;
      a.spawnedAtMs = step.nextSpawnedAtMs;
      if (writeIdx !== i) {
        this.active[writeIdx] = a;
      }
      writeIdx += 1;
    }
    if (writeIdx !== this.active.length) {
      this.active.length = writeIdx;
    }
    this.renderCurrentFrame();
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.canvasReady = true;
        this.canvasDirty = false;
        this.lastDirtyMinY = 0;
        this.lastDirtyMaxY = 0;
        const cw: number = this.ctx.width;
        const ch: number = this.ctx.height;
        if (Number.isFinite(cw) && cw > 0 && Number.isFinite(ch) && ch > 0) {
          this.canvasW = cw;
          this.canvasH = ch;
        }
        if (this.pausedForTransition) {
          this.needsRelayoutAfterTransition = true;
          this.repaintFrozenDanmakuDuringTransition();
          return;
        }
        if (this.dmEnabled && this.canvasW > 0 && this.canvasH > 0 && this.active.length > 0) {
          this.animatedTopControlsAvoid = this.resolveTargetControlsAvoid();
          const nextGlyphFp: string = this.computeGlyphFingerprint();
          const rebuildSprites: boolean = shouldRebuildDanmakuSpritesOnStyleChange(this.lastGlyphFingerprint, nextGlyphFp);
          this.lastGlyphFingerprint = nextGlyphFp;
          this.spritesBuiltThisFrame = 0;
          this.relayoutActive(rebuildSprites);
          this.renderCurrentFrame();
        }
        this.updateLoopState();
      })
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const w: number = Number(newVal.width);
        const h: number = Number(newVal.height);
        if (Number.isFinite(w) && Number.isFinite(h) && (w !== this.canvasW || h !== this.canvasH)) {
          const wasZero: boolean = this.canvasW <= 0 || this.canvasH <= 0;
          this.canvasW = w;
          this.canvasH = h;
          this.lastDirtyMinY = 0;
          this.lastDirtyMaxY = 0;
          if (this.pausedForTransition) {
            // 转场/横竖屏旋转过渡期仅记录最新尺寸，待过渡落定后一次性重排；同时零新建精灵回绘冻结帧防 Canvas 清空闪烁
            this.needsRelayoutAfterTransition = true;
            if (this.canvasReady) {
              this.repaintFrozenDanmakuDuringTransition();
            }
            return;
          }
          if (this.dmEnabled && w > 0 && h > 0 && this.active.length > 0) {
            this.animatedTopControlsAvoid = this.resolveTargetControlsAvoid();
            const nextGlyphFp: string = this.computeGlyphFingerprint();
            const rebuildSprites: boolean = shouldRebuildDanmakuSpritesOnStyleChange(this.lastGlyphFingerprint, nextGlyphFp);
            this.lastGlyphFingerprint = nextGlyphFp;
            this.spritesBuiltThisFrame = 0;
            this.relayoutActive(rebuildSprites);
            this.renderCurrentFrame();
          }
          if (wasZero && w > 0 && h > 0) {
            this.updateLoopState();
          }
        }
      })
      .hitTestBehavior(HitTestMode.None)
  }
}
