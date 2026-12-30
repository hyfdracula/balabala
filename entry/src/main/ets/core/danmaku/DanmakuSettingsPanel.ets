import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AppSettings,
  PrefsStore,
  applyDanmakuPresetTo,
  detectDanmakuPreset,
  resetDanmakuDefaultsTo
} from '../storage/PrefsStore';
import {
  CustomFontImportResult,
  DANMAKU_FONT_CUSTOM,
  DANMAKU_FONT_DEFAULT,
  DANMAKU_FONT_HARMONY_SANS,
  DANMAKU_FONT_MONOSPACE,
  DANMAKU_FONT_SERIF,
  DanmakuFontManager,
  danmakuFontDisplayLabel
} from './DanmakuFontManager';
import {
  STORY_DANMAKU_FONT_SCALE_FOLLOW,
  formatStoryDanmakuFontScaleSummary,
  normalizeStoryDanmakuFontScale,
  resolveEffectiveDanmakuFontScale
} from './DanmakuFontScaleRules';
import {
  computeDanmakuBaseFont,
  danmakuFontString,
  renderStyledDanmakuText
} from './DanmakuOverlay';

export interface DanmakuSendColor {
  name: string;
  hex: string;
  dec: number;
}

export interface DanmakuChoice {
  id: string;
  label: string;
}

export interface DanmakuAreaChoice {
  ratio: number;
  label: string;
}

export const DANMAKU_SEND_COLORS: DanmakuSendColor[] = [
  { name: '纯白', hex: '#FFFFFF', dec: 16777215 },
  { name: '珊瑚粉', hex: '#FB7299', dec: 16478873 },
  { name: '正红', hex: '#FE0302', dec: 16646914 },
  { name: '橘橙', hex: '#FF7204', dec: 16740868 },
  { name: '明黄', hex: '#FFFF00', dec: 16776960 },
  { name: '翠绿', hex: '#00CD00', dec: 52480 },
  { name: '青蓝', hex: '#00E5FF', dec: 58879 },
  { name: '蔚蓝', hex: '#4169E1', dec: 4286945 },
  { name: '亮紫', hex: '#A855F7', dec: 11032055 }
];

export const DANMAKU_AREA_CHOICES: DanmakuAreaChoice[] = [
  { ratio: 0.17, label: '1/6 屏' },
  { ratio: 0.25, label: '1/4 屏' },
  { ratio: 0.35, label: '1/3 屏' },
  { ratio: 0.5, label: '半屏' },
  { ratio: 0.75, label: '3/4 屏' },
  { ratio: 1.0, label: '满屏' }
];

export const DANMAKU_FONT_QUICK_SCALES: number[] = [0.65, 0.8, 0.9, 1.05, 1.25];

export const DANMAKU_STROKE_CHOICES: DanmakuChoice[] = [
  { id: 'outline', label: '经典描边' },
  { id: 'shadow', label: '柔和阴影' },
  { id: 'both', label: '描边+阴影' },
  { id: 'none', label: '无描边' }
];

export const DANMAKU_WEIGHT_CHOICES: DanmakuChoice[] = [
  { id: 'normal', label: '常规' },
  { id: 'medium', label: '中等' },
  { id: 'bold', label: '加粗' }
];

export const DANMAKU_FONT_CHOICES: DanmakuChoice[] = [
  { id: DANMAKU_FONT_DEFAULT, label: '跟随系统' },
  { id: DANMAKU_FONT_HARMONY_SANS, label: '鸿蒙黑体' },
  { id: DANMAKU_FONT_SERIF, label: '衬线体' },
  { id: DANMAKU_FONT_MONOSPACE, label: '等宽体' }
];

export const DANMAKU_DENSITY_CHOICES: DanmakuChoice[] = [
  { id: 'sparse', label: '精简' },
  { id: 'balanced', label: '适中' },
  { id: 'dense', label: '密集' },
  { id: 'unlimited', label: '不限' }
];

export function danmakuAreaShortLabel(ratio: number): string {
  if (ratio <= 0) {
    return '跟随全局';
  }
  if (ratio <= 0.2) {
    return '1/6 屏';
  }
  if (ratio <= 0.29) {
    return '1/4 屏';
  }
  if (ratio <= 0.42) {
    return '1/3 屏';
  }
  if (ratio <= 0.62) {
    return '半屏';
  }
  if (ratio <= 0.88) {
    return '3/4 屏';
  }
  return '满屏';
}

export function danmakuColorHexOf(dec: number): string {
  for (let i = 0; i < DANMAKU_SEND_COLORS.length; i++) {
    if (DANMAKU_SEND_COLORS[i].dec === dec) {
      return DANMAKU_SEND_COLORS[i].hex;
    }
  }
  return '#FFFFFF';
}

/**
 * 实时弹幕样式预览画布（与 DanmakuOverlay 共用同一套字号/描边/阴影/位置渲染管线，拖动滑块所见即所得）。
 */
@Component
export struct DanmakuPreviewCard {
  @Prop @Watch('redraw') opacityLevel: number = 0.85;
  @Prop @Watch('redraw') fontScale: number = 0.9;
  @Prop @Watch('redraw') displayArea: number = 0.35;
  @Prop @Watch('redraw') lineHeightScale: number = 1.28;
  @Prop @Watch('redraw') strokeStyle: string = 'outline';
  @Prop @Watch('redraw') strokeWidth: number = 1.4;
  @Prop @Watch('redraw') fontWeightMode: string = 'medium';
  @Prop @Watch('redraw') fontFamily: string = DANMAKU_FONT_DEFAULT;
  @Prop @Watch('redraw') customFontName: string = '';
  @Prop @Watch('redraw') topMargin: number = 2;
  @Prop @Watch('redraw') adaptiveSize: boolean = true;
  @Prop @Watch('redraw') uniformWhite: boolean = false;
  @Prop @Watch('redraw') blockColor: boolean = false;
  @Prop @Watch('redraw') mergeDup: boolean = true;
  @Prop @Watch('redraw') isLive: boolean = false;
  @Prop @Watch('redraw') liveShowUser: boolean = false;
  @Prop cardHeight: number = 96;
  @StorageLink(StorageKeys.DANMAKU_FONT_REV) @Watch('redraw') danmakuFontRev: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private w: number = 0;
  private h: number = 0;
  private ready: boolean = false;

  private redraw(): void {
    if (!this.ready || this.w <= 0 || this.h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, this.w, this.h);

    // 模拟真实视频亮暗交错背景，便于同时观察描边/阴影在亮暗区域的清晰度
    const grad: CanvasGradient = ctx.createLinearGradient(0, 0, this.w, this.h);
    grad.addColorStop(0.0, '#141B29');
    grad.addColorStop(0.48, '#2D3A52');
    grad.addColorStop(0.76, '#64748B');
    grad.addColorStop(1.0, '#1C2434');
    ctx.globalAlpha = 1.0;
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, this.w, this.h);

    // 绘制显示区域边界参考线
    const areaRatio: number = Math.max(0.15, Math.min(1.0, Number.isFinite(this.displayArea) ? this.displayArea : 0.35));
    const areaY: number = Math.min(this.h - 2, Math.max(12, Math.round(this.h * areaRatio)));
    ctx.save();
    ctx.strokeStyle = 'rgba(255,255,255,0.28)';
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 4]);
    ctx.beginPath();
    ctx.moveTo(0, areaY);
    ctx.lineTo(this.w, areaY);
    ctx.stroke();
    ctx.restore();

    // 以常规半屏舞台高度（220vp）为参考呈现直观字号比例
    const baseFont: number = computeDanmakuBaseFont(this.w, this.adaptiveSize ? 220 : 400, this.fontScale, this.adaptiveSize);
    const lhScale: number = Math.max(1.05, Math.min(2.2, Number.isFinite(this.lineHeightScale) ? this.lineHeightScale : 1.28));
    const lineH: number = Math.max(baseFont + 2, Math.round(baseFont * lhScale));
    const topPad: number = Math.min(28, Math.max(0, Math.round(this.topMargin * 0.65)));
    const vertInset: number = Math.max(0, Math.round((lineH - baseFont) * 0.5));

    const line1Text: string = this.isLive && this.liveShowUser ? '小电视: 主播太强了！' : '前方高能预警 · 画面太清晰了';
    const line2Text: string = this.mergeDup
      ? (this.isLive && this.liveShowUser ? '观众A: 哈哈哈 ×6' : '哈哈哈太真实了 ×6')
      : (this.isLive && this.liveShowUser ? '观众A: 666666' : '这波操作直接满分');
    const line3Text: string = this.isLive ? '直播实时弹幕预览' : '自己发送的弹幕会高亮边框';

    ctx.globalAlpha = Math.max(0.15, Math.min(1.0, Number.isFinite(this.opacityLevel) ? this.opacityLevel : 0.85));
    ctx.font = danmakuFontString(this.fontWeightMode, baseFont, this.fontFamily);

    const y0: number = topPad + vertInset;
    const w0: number = ctx.measureText(line1Text).width + 8;
    renderStyledDanmakuText(
      ctx, line1Text, 12, y0, baseFont, '#FFFFFF',
      this.strokeStyle, this.strokeWidth, this.fontWeightMode, this.uniformWhite, false, w0, this.fontFamily
    );

    const y1: number = topPad + lineH + vertInset;
    if (y1 + baseFont <= this.h - 4) {
      const color2: string = this.blockColor ? '#FFFFFF' : '#FFD666';
      const w1: number = ctx.measureText(line2Text).width + 8;
      const x1: number = Math.max(12, Math.min(this.w - w1 - 10, Math.round(this.w * 0.34)));
      renderStyledDanmakuText(
        ctx, line2Text, x1, y1, baseFont, color2,
        this.strokeStyle, this.strokeWidth, this.fontWeightMode, this.uniformWhite, false, w1, this.fontFamily
      );
    }

    const y2: number = topPad + lineH * 2 + vertInset;
    if (y2 + baseFont <= this.h - 4) {
      const w2: number = ctx.measureText(line3Text).width + 8;
      renderStyledDanmakuText(
        ctx, line3Text, 18, y2, baseFont, '#FFFFFF',
        this.strokeStyle, this.strokeWidth, this.fontWeightMode, this.uniformWhite, !this.isLive, w2, this.fontFamily
      );
    }

    // 右下角微缩标签显示当前字体与区域占比
    ctx.globalAlpha = 0.72;
    ctx.textBaseline = 'bottom';
    ctx.font = 'normal 10vp sans-serif';
    const fontBadge: string = danmakuFontDisplayLabel(this.fontFamily, this.customFontName);
    const badge: string = fontBadge + ' · ' + danmakuAreaShortLabel(areaRatio) + ' · ' + Math.round(this.fontScale * 100) + '%';
    const bw: number = ctx.measureText(badge).width;
    ctx.fillStyle = '#E2E8F0';
    ctx.fillText(badge, Math.max(8, this.w - bw - 8), this.h - 5);
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(this.cardHeight)
      .borderRadius(Tokens.rMd)
      .clip(true)
      .border({ width: 0.5, color: Tokens.line })
      .onReady(() => {
        this.ready = true;
        this.redraw();
      })
      .onAreaChange((_old: Area, next: Area) => {
        const nw: number = Number(next.width);
        const nh: number = Number(next.height);
        if (Number.isFinite(nw) && nw > 0 && Number.isFinite(nh) && nh > 0) {
          this.w = nw;
          this.h = nh;
          this.redraw();
        }
      })
  }
}

/** 弹幕面板响应式选项胶囊（独立 @Component + @Prop 避免 @Builder 值传递不刷新） */
@Component
struct DanmakuChipButton {
  @Prop label: string = '';
  @Prop active: boolean = false;
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Text(this.label)
      .fontSize(11.5)
      .fontWeight(this.active ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.active ? Tokens.accentInk : Tokens.fg)
      .padding({ left: 11, right: 11, top: 6, bottom: 6 })
      .margin({ right: 6, bottom: 6 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.active ? Tokens.accent : Tokens.surface2)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .onClick(() => {
        Haptics.tick();
        this.onTap();
      })
  }
}

/**
 * 播放页 / 直播间 / Story 竖屏页通用弹幕全能自定义面板：
 * - 顶部自带所见即所得实时预览画布 + 3 套场景一键预设（极简观影 / 标准清爽 / 热烈互动）+ 一键重置；
 * - 分组页签：显示与样式 | 屏蔽与聚合 | 直播专属（直播间自动展示）；
 * - 所有调整即时写入 PrefsStore 并通过回调 + settingsRev 秒同步生效。
 */
@Component
export struct DanmakuQuickPanel {
  @Prop isLive: boolean = false;
  @Prop isStory: boolean = false;
  @Prop storyDanmakuOn: boolean = false;
  @Prop bottomInset: number = 20;
  onSettingsChanged: () => void = () => {};
  onStoryToggle: (on: boolean) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('danmakuRev') @Watch('onExternalRev') danmakuRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeTab: string = 'style'; // 'style' | 'filter' | 'live'
  @State private wordInput: string = '';
  @State private ruleJsonInput: string = '';
  @State private importingFont: boolean = false;

  private async importCustomDanmakuFont(): Promise<void> {
    if (this.importingFont) {
      return;
    }
    this.importingFont = true;
    const res: CustomFontImportResult = await DanmakuFontManager.pickAndImportCustomFont();
    this.importingFont = false;
    if (res.cancelled) {
      return;
    }
    if (!res.ok) {
      Haptics.warn();
      Toast.err(res.errorMsg !== '' ? res.errorMsg : '导入字体失败');
      return;
    }
    this.mutate((c: AppSettings) => {
      c.danmakuFontFamily = DANMAKU_FONT_CUSTOM;
      c.danmakuCustomFontPath = res.relativePath;
      c.danmakuCustomFontName = res.displayName;
    });
    Haptics.success();
    Toast.ok('已应用弹幕字体：' + res.displayName);
  }

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
  }

  private onExternalRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private mutate(fn: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    fn(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
    this.onSettingsChanged();
  }

  private effectivePreviewArea(): number {
    if (this.isLive && this.cfg.danmakuLiveArea > 0) {
      return this.cfg.danmakuLiveArea;
    }
    return this.cfg.danmakuArea;
  }

  private effectivePreviewFontScale(): number {
    return resolveEffectiveDanmakuFontScale(
      this.cfg.danmakuFontScale,
      this.cfg.storyDanmakuFontScale,
      this.isStory
    );
  }

  private exportRulesJson(): void {
    const payload: Record<string, Object> = {};
    payload['danmakuBlockedWords'] = this.cfg.danmakuBlockedWords;
    payload['danmakuBlockedHashes'] = this.cfg.danmakuBlockedHashes;
    payload['words'] = this.cfg.danmakuBlockedWords;
    payload['hashes'] = this.cfg.danmakuBlockedHashes;
    if (Format.copyText(JSON.stringify(payload))) {
      Haptics.success();
      Toast.ok('已复制弹幕规则（词 ' + this.cfg.danmakuBlockedWords.length + ' · 用户 ' + this.cfg.danmakuBlockedHashes.length + '）');
    }
  }

  private importRulesJson(): void {
    const raw: string = this.ruleJsonInput.trim();
    if (raw === '') {
      Toast.info('请先粘贴规则 JSON 或按行分隔的关键词/正则');
      return;
    }
    let addedWords: number = 0;
    let addedHashes: number = 0;
    const nextWords: string[] = this.cfg.danmakuBlockedWords.slice();
    const nextHashes: string[] = this.cfg.danmakuBlockedHashes.slice();
    const pushArr = (arr: Object[], dst: string[], isWord: boolean): void => {
      for (let i = 0; i < arr.length; i++) {
        const s: string = String(arr[i] ?? '').trim();
        if (s !== '' && dst.indexOf(s) < 0) {
          dst.push(s);
          if (isWord) {
            addedWords += 1;
          } else {
            addedHashes += 1;
          }
        }
      }
    };
    try {
      const parsed: Object = JSON.parse(raw) as Object;
      if (Array.isArray(parsed)) {
        pushArr(parsed as Object[], nextWords, true);
      } else {
        const obj: Record<string, Object> = parsed as Record<string, Object>;
        const ws1: Object | undefined = obj['danmakuBlockedWords'];
        const ws2: Object | undefined = obj['words'];
        if (Array.isArray(ws1)) {
          pushArr(ws1 as Object[], nextWords, true);
        } else if (Array.isArray(ws2)) {
          pushArr(ws2 as Object[], nextWords, true);
        }
        const hs1: Object | undefined = obj['danmakuBlockedHashes'];
        const hs2: Object | undefined = obj['hashes'];
        if (Array.isArray(hs1)) {
          pushArr(hs1 as Object[], nextHashes, false);
        } else if (Array.isArray(hs2)) {
          pushArr(hs2 as Object[], nextHashes, false);
        }
      }
    } catch (_e) {
      const lines: string[] = raw.split(/\r?\n/);
      for (let i = 0; i < lines.length; i++) {
        const s: string = lines[i].trim();
        if (s !== '' && nextWords.indexOf(s) < 0) {
          nextWords.push(s);
          addedWords += 1;
        }
      }
    }
    this.ruleJsonInput = '';
    this.mutate((c: AppSettings) => {
      c.danmakuBlockedWords = nextWords;
      c.danmakuBlockedHashes = nextHashes;
    });
    Haptics.success();
    Toast.ok('已导入弹幕规则：+' + addedWords + ' 词，+' + addedHashes + ' 用户');
  }

  @Builder
  tabPill(id: string, label: string) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.activeTab === id ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeTab === id ? Tokens.accentInk : Tokens.fg)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .padding({ top: 7, bottom: 7 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.activeTab === id ? Tokens.accent : Color.Transparent)
      .onClick(() => {
        if (this.activeTab !== id) {
          Haptics.tick();
          this.activeTab = id;
        }
      })
  }

  build() {
    Column({ space: 0 }) {
      // 标题栏：标题 + 一键重置 + 弹幕主开关
      Row({ space: 8 }) {
        Text(this.isLive ? '直播弹幕设置' : (this.isStory ? '竖屏弹幕设置' : '弹幕设置'))
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('恢复默认')
          .fontSize(11.5)
          .fontColor(Tokens.fg)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.soft();
            this.mutate((c: AppSettings) => {
              resetDanmakuDefaultsTo(c);
            });
            Toast.info('已恢复弹幕默认样式');
          })
        Toggle({ type: ToggleType.Switch, isOn: this.isStory ? this.storyDanmakuOn : this.cfg.danmakuOn })
          .selectedColor(Tokens.accent)
          .onChange((val: boolean) => {
            const curOn: boolean = this.isStory ? this.storyDanmakuOn : this.cfg.danmakuOn;
            if (val === curOn) {
              return;
            }
            Haptics.toggle(val);
            if (this.isStory) {
              this.onStoryToggle(val);
            } else {
              this.mutate((c: AppSettings) => { c.danmakuOn = val; });
            }
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 14, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      // 单层 Column 内容直接交由 bindSheet 内置 SheetScroll 垂直滚动，避免嵌套 List 导致横屏滑不动
      Column({ space: 14 }) {
        DanmakuPreviewCard({
          opacityLevel: this.cfg.danmakuOpacity,
          fontScale: this.effectivePreviewFontScale(),
          displayArea: this.effectivePreviewArea(),
          lineHeightScale: this.cfg.danmakuLineHeight,
          strokeStyle: this.cfg.danmakuStrokeStyle,
          strokeWidth: this.cfg.danmakuStrokeWidth,
          fontWeightMode: this.cfg.danmakuFontWeight,
          fontFamily: this.cfg.danmakuFontFamily,
          customFontName: this.cfg.danmakuCustomFontName,
          topMargin: this.cfg.danmakuTopMargin,
          adaptiveSize: this.cfg.danmakuAdaptiveSize,
          uniformWhite: this.cfg.danmakuUniformWhite,
          blockColor: this.cfg.danmakuBlockColor,
          mergeDup: this.cfg.danmakuMergeDup,
          isLive: this.isLive,
          liveShowUser: this.cfg.danmakuLiveShowUser,
          cardHeight: 78
        })

        Row({ space: 4 }) {
          this.tabPill('style', '显示与样式')
          this.tabPill('filter', '屏蔽与防刷屏')
          if (this.isLive) {
            this.tabPill('live', '直播专属')
          }
        }
        .width('100%')
        .padding(3)
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)

        if (this.activeTab === 'style') {
          if (this.isStory) {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text('纯净模式显示弹幕')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                Text('进入 Story 纯净沉浸模式时仍保留弹幕飘屏（需开启竖屏弹幕）')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.cfg.storyPureShowDanmaku })
                .id('story_dm_panel_pure_show_toggle')
                .selectedColor(Tokens.accent)
                .onChange((val: boolean) => {
                  if (val === this.cfg.storyPureShowDanmaku) {
                    return;
                  }
                  Haptics.toggle(val);
                  this.mutate((c: AppSettings) => { c.storyPureShowDanmaku = val; });
                  Toast.info(val
                    ? (this.storyDanmakuOn ? '已开启 Story 纯净模式弹幕' : '已开启纯净模式弹幕（打开上方竖屏弹幕开关即生效）')
                    : 'Story 纯净模式将隐藏弹幕');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
          }

          // 1. 场景一键预设
          Column({ space: 6 }) {
            Text('一键风格预设').fontSize(Tokens.fsCaption).fontWeight(FontWeight.Medium).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              Text('极简观影')
                .fontSize(12)
                .fontWeight(detectDanmakuPreset(this.cfg) === 'minimal' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(detectDanmakuPreset(this.cfg) === 'minimal' ? Tokens.accentInk : Tokens.fg)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(detectDanmakuPreset(this.cfg) === 'minimal' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tick();
                  this.mutate((c: AppSettings) => { applyDanmakuPresetTo(c, 'minimal'); });
                  Toast.info('已应用「极简观影」弹幕预设');
                })
              Text('标准清爽')
                .fontSize(12)
                .fontWeight(detectDanmakuPreset(this.cfg) === 'clean' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(detectDanmakuPreset(this.cfg) === 'clean' ? Tokens.accentInk : Tokens.fg)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(detectDanmakuPreset(this.cfg) === 'clean' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tick();
                  this.mutate((c: AppSettings) => { applyDanmakuPresetTo(c, 'clean'); });
                  Toast.info('已应用「标准清爽」弹幕预设');
                })
              Text('热烈互动')
                .fontSize(12)
                .fontWeight(detectDanmakuPreset(this.cfg) === 'lively' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(detectDanmakuPreset(this.cfg) === 'lively' ? Tokens.accentInk : Tokens.fg)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(detectDanmakuPreset(this.cfg) === 'lively' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tick();
                  this.mutate((c: AppSettings) => { applyDanmakuPresetTo(c, 'lively'); });
                  Toast.info('已应用「热烈互动」弹幕预设');
                })
            }.width('100%')
          }.width('100%')

          // 2. 字号缩放（50% ~ 160%）+ 快捷档位（Story 模式支持默认跟随全局或单独设置竖屏字号）
          Column({ space: 6 }) {
            if (this.isStory) {
              Row({ space: 6 }) {
                Text('Story 弹幕字号')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (this.cfg.storyDanmakuFontScale > 0) {
                  Text('恢复跟随')
                    .id('story_dm_panel_font_follow_btn')
                    .fontSize(11)
                    .fontColor(Tokens.fg)
                    .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .flexShrink(0)
                    .onClick(() => {
                      Haptics.tick();
                      this.mutate((c: AppSettings) => { c.storyDanmakuFontScale = STORY_DANMAKU_FONT_SCALE_FOLLOW; });
                      Toast.info('Story 弹幕字号已恢复跟随全局');
                    })
                }
                Text(formatStoryDanmakuFontScaleSummary(this.cfg.danmakuFontScale, this.cfg.storyDanmakuFontScale))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accent)
                  .flexShrink(0)
              }.width('100%').alignItems(VerticalAlign.Center)
              Text('默认与横屏全屏统一；调节滑块或档位可单独设置 Story 字号')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .width('100%')
              Slider({ value: Math.round(this.effectivePreviewFontScale() * 100), min: 50, max: 160, step: 5 })
                .id('story_dm_panel_font_slider')
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  const nextScale: number = Math.round(v) / 100;
                  const curEffective: number = this.effectivePreviewFontScale();
                  if (Math.abs(nextScale - curEffective) < 0.005) {
                    return;
                  }
                  this.mutate((c: AppSettings) => { c.storyDanmakuFontScale = normalizeStoryDanmakuFontScale(nextScale); });
                })
              Row({ space: 6 }) {
                ForEach(DANMAKU_FONT_QUICK_SCALES, (sc: number) => {
                  Text(sc === 0.65 ? '极小' : (sc === 0.8 ? '偏小' : (sc === 0.9 ? '标准' : (sc === 1.05 ? '偏大' : '超大'))))
                    .fontSize(11)
                    .fontWeight(this.cfg.storyDanmakuFontScale > 0 && Math.abs(this.cfg.storyDanmakuFontScale - sc) < 0.04 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.cfg.storyDanmakuFontScale > 0 && Math.abs(this.cfg.storyDanmakuFontScale - sc) < 0.04 ? Tokens.accentInk : Tokens.fg)
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .padding({ top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.cfg.storyDanmakuFontScale > 0 && Math.abs(this.cfg.storyDanmakuFontScale - sc) < 0.04 ? Tokens.accent : Tokens.surface2)
                    .onClick(() => {
                      Haptics.tick();
                      this.mutate((c: AppSettings) => { c.storyDanmakuFontScale = normalizeStoryDanmakuFontScale(sc); });
                    })
                }, (sc: number) => 'sfqs_' + sc + '_' + (this.cfg.storyDanmakuFontScale > 0 && Math.abs(this.cfg.storyDanmakuFontScale - sc) < 0.04 ? '1' : '0'))
              }.width('100%')
            } else {
              Row() {
                Text('弹幕字号').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                Blank()
                Text(Math.round(this.cfg.danmakuFontScale * 100) + '%').fontSize(Tokens.fsCaption).fontWeight(FontWeight.Bold).fontColor(Tokens.accent)
              }.width('100%')
              Slider({ value: Math.round(this.cfg.danmakuFontScale * 100), min: 50, max: 160, step: 5 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.danmakuFontScale = Math.round(v) / 100; });
                })
              Row({ space: 6 }) {
                ForEach(DANMAKU_FONT_QUICK_SCALES, (sc: number) => {
                  Text(sc === 0.65 ? '极小' : (sc === 0.8 ? '偏小' : (sc === 0.9 ? '标准' : (sc === 1.05 ? '偏大' : '超大'))))
                    .fontSize(11)
                    .fontWeight(Math.abs(this.cfg.danmakuFontScale - sc) < 0.04 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(Math.abs(this.cfg.danmakuFontScale - sc) < 0.04 ? Tokens.accentInk : Tokens.fg)
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .padding({ top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Math.abs(this.cfg.danmakuFontScale - sc) < 0.04 ? Tokens.accent : Tokens.surface2)
                    .onClick(() => {
                      Haptics.tick();
                      this.mutate((c: AppSettings) => { c.danmakuFontScale = sc; });
                    })
                }, (sc: number) => 'fqs_' + sc)
              }.width('100%')
            }
          }.width('100%')

          // 3. 显示区域 + 顶部起始位置 + 顶栏避让开关
          Column({ space: 8 }) {
            Text(this.isLive && this.cfg.danmakuLiveArea > 0 ? '显示区域与位置（当前由直播独立区域覆盖）' : '显示区域与位置')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.fg)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(DANMAKU_AREA_CHOICES, (item: DanmakuAreaChoice) => {
                DanmakuChipButton({
                  label: item.label,
                  active: Math.abs(this.cfg.danmakuArea - item.ratio) < 0.04,
                  onTap: () => {
                    this.mutate((c: AppSettings) => { c.danmakuArea = item.ratio; });
                  }
                })
              }, (item: DanmakuAreaChoice) => 'area_' + item.ratio)
            }.width('100%')

            Row() {
              Text('顶部起始边距（越小越靠上）').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.danmakuTopMargin + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }.width('100%')
            Slider({ value: this.cfg.danmakuTopMargin, min: 0, max: 48, step: 2 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.danmakuTopMargin = Math.round(v); });
              })

            if (!this.isStory) {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text('弹幕避让顶部控制栏')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Text('默认关闭，弹幕固定按上方区域与边距停留在顶部；开启后唤出顶栏时自动下移避让')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.cfg.danmakuAvoidTopControls })
                  .id('dm_panel_avoid_top_controls_toggle')
                  .selectedColor(Tokens.accent)
                  .onChange((val: boolean) => {
                    if (val === this.cfg.danmakuAvoidTopControls) {
                      return;
                    }
                    Haptics.toggle(val);
                    this.mutate((c: AppSettings) => { c.danmakuAvoidTopControls = val; });
                    Toast.info(val ? '已开启唤出顶栏时弹幕下移避让' : '已关闭顶栏避让，弹幕将固定在顶部显示');
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 10, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
            }
          }.width('100%')

          // 4. 不透明度 / 行高 / 滚动速度
          Column({ space: 8 }) {
            Row() {
              Text('不透明度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(Math.round(this.cfg.danmakuOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }.width('100%')
            Slider({ value: Math.round(this.cfg.danmakuOpacity * 100), min: 15, max: 100, step: 5 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.danmakuOpacity = Math.round(v) / 100; });
              })

            Row() {
              Text('行高倍率（越小越紧凑）').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.danmakuLineHeight.toFixed(2) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }.width('100%')
            Slider({ value: Math.round(this.cfg.danmakuLineHeight * 20), min: 21, max: 40, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.danmakuLineHeight = Math.round(v) / 20; });
              })

            Row() {
              Text('滚动速度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.danmakuSpeed.toFixed(1) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }.width('100%')
            Slider({ value: Math.round(this.cfg.danmakuSpeed * 10), min: 5, max: 20, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.danmakuSpeed = Math.round(v) / 10; });
              })
          }.width('100%')

          // 5. 描边阴影风格 / 强度 / 字重 / 密度 / 观感增强开关
          Column({ space: 8 }) {
            Text('描边与阴影效果').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(DANMAKU_STROKE_CHOICES, (opt: DanmakuChoice) => {
                DanmakuChipButton({
                  label: opt.label,
                  active: this.cfg.danmakuStrokeStyle === opt.id,
                  onTap: () => {
                    this.mutate((c: AppSettings) => { c.danmakuStrokeStyle = opt.id; });
                  }
                })
              }, (opt: DanmakuChoice) => 'st_' + opt.id)
            }.width('100%')

            if (this.cfg.danmakuStrokeStyle !== 'none') {
              Row() {
                Text('描边 / 阴影强度').fontSize(Tokens.fsCaption).fontColor(Tokens.fg)
                Blank()
                Text(this.cfg.danmakuStrokeWidth.toFixed(1)).fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
              }.width('100%')
              Slider({ value: Math.round(this.cfg.danmakuStrokeWidth * 10), min: 5, max: 30, step: 1 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.danmakuStrokeWidth = Math.round(v) / 10; });
                })
            }

            Text('弹幕字体（独立于全局字体）').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(DANMAKU_FONT_CHOICES, (opt: DanmakuChoice) => {
                DanmakuChipButton({
                  label: opt.label,
                  active: this.cfg.danmakuFontFamily === opt.id,
                  onTap: () => {
                    this.mutate((c: AppSettings) => { c.danmakuFontFamily = opt.id; });
                  }
                })
              }, (opt: DanmakuChoice) => 'ff_' + opt.id)
              if (this.cfg.danmakuCustomFontPath !== '') {
                DanmakuChipButton({
                  label: this.cfg.danmakuCustomFontName !== '' ? ('自定义: ' + this.cfg.danmakuCustomFontName) : '已导入字体',
                  active: this.cfg.danmakuFontFamily === DANMAKU_FONT_CUSTOM,
                  onTap: () => {
                    if (DanmakuFontManager.ensureCustomFontLoaded(this.cfg.danmakuCustomFontPath)) {
                      this.mutate((c: AppSettings) => { c.danmakuFontFamily = DANMAKU_FONT_CUSTOM; });
                    } else {
                      Toast.err('已导入的字体文件不存在，请重新导入');
                    }
                  }
                })
              }
              DanmakuChipButton({
                label: this.importingFont ? '导入中...' : (this.cfg.danmakuCustomFontPath !== '' ? '更换字体文件' : '+ 导入 TTF/OTF'),
                active: false,
                onTap: () => {
                  void this.importCustomDanmakuFont();
                }
              })
            }.width('100%')

            Text('字体粗细').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              ForEach(DANMAKU_WEIGHT_CHOICES, (opt: DanmakuChoice) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.cfg.danmakuFontWeight === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.danmakuFontWeight === opt.id ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.danmakuFontWeight === opt.id ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.danmakuFontWeight = opt.id; });
                  })
              }, (opt: DanmakuChoice) => 'wt_' + opt.id)
            }.width('100%')

            Text('同屏弹幕密度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              ForEach(DANMAKU_DENSITY_CHOICES, (opt: DanmakuChoice) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.cfg.danmakuDensity === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.danmakuDensity === opt.id ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.danmakuDensity === opt.id ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.danmakuDensity = opt.id; });
                  })
              }, (opt: DanmakuChoice) => 'dn_' + opt.id)
            }.width('100%')

            Text('视觉增强').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              DanmakuChipButton({
                label: '小窗/全屏自适应字号',
                active: this.cfg.danmakuAdaptiveSize,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuAdaptiveSize = !c.danmakuAdaptiveSize; });
                }
              })
              DanmakuChipButton({
                label: '统一纯白文字',
                active: this.cfg.danmakuUniformWhite,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuUniformWhite = !c.danmakuUniformWhite; });
                }
              })
              DanmakuChipButton({
                label: '底部避让字幕',
                active: this.cfg.danmakuBottomAvoidSub,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuBottomAvoidSub = !c.danmakuBottomAvoidSub; });
                }
              })
            }.width('100%')

            if (!this.isStory) {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text('点击弹幕弹出操作菜单')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Text('关闭后点按视频仅控制播控，点到弹幕不弹出更多操作')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.cfg.danmakuClickEnabled })
                  .selectedColor(Tokens.accent)
                  .onChange((val: boolean) => {
                    if (val === this.cfg.danmakuClickEnabled) {
                      return;
                    }
                    Haptics.toggle(val);
                    this.mutate((c: AppSettings) => { c.danmakuClickEnabled = val; });
                    Toast.info(val ? '已开启点击弹幕弹出操作菜单' : '已关闭点击弹幕操作，点到弹幕不再弹窗');
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 10, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
            }
          }.width('100%')
        } else if (this.activeTab === 'filter') {
          // 1. 按类型屏蔽 & Pakku 合并
          Column({ space: 8 }) {
            Text('按类型过滤与 Pakku 防刷屏').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              DanmakuChipButton({
                label: '屏蔽滚动',
                active: this.cfg.danmakuBlockScroll,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuBlockScroll = !c.danmakuBlockScroll; });
                }
              })
              DanmakuChipButton({
                label: '屏蔽顶部',
                active: this.cfg.danmakuBlockTop,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuBlockTop = !c.danmakuBlockTop; });
                }
              })
              DanmakuChipButton({
                label: '屏蔽底部',
                active: this.cfg.danmakuBlockBottom,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuBlockBottom = !c.danmakuBlockBottom; });
                }
              })
              DanmakuChipButton({
                label: '屏蔽彩色',
                active: this.cfg.danmakuBlockColor,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuBlockColor = !c.danmakuBlockColor; });
                }
              })
              DanmakuChipButton({
                label: '合并重复弹幕',
                active: this.cfg.danmakuMergeDup,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuMergeDup = !c.danmakuMergeDup; });
                }
              })
              DanmakuChipButton({
                label: 'Pakku 放大合并字号',
                active: this.cfg.danmakuMergeScaleOn,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuMergeScaleOn = !c.danmakuMergeScaleOn; });
                }
              })
            }.width('100%')

            if (!this.isLive) {
              Row() {
                Text('智能权重屏蔽等级').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                Blank()
                Text(this.cfg.danmakuMinWeight <= 0 ? '关闭' : ('等级 ' + this.cfg.danmakuMinWeight))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
              }.width('100%')
              Slider({ value: this.cfg.danmakuMinWeight, min: 0, max: 10, step: 1 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.danmakuMinWeight = Math.round(v); });
                })
            }

            if (this.cfg.danmakuMergeDup && this.cfg.danmakuMergeScaleOn) {
              Row() {
                Text('放大起效阈值').fontSize(Tokens.fsCaption).fontColor(Tokens.fg)
                Blank()
                Text(this.cfg.danmakuMergeThreshold + ' 条起').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
              }.width('100%')
              Slider({ value: this.cfg.danmakuMergeThreshold, min: 2, max: 8, step: 1 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.danmakuMergeThreshold = Math.round(v); });
                })

              Row() {
                Text('字号增长率').fontSize(Tokens.fsCaption).fontColor(Tokens.fg)
                Blank()
                Text('+' + Math.round(this.cfg.danmakuMergeRate * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
              }.width('100%')
              Slider({ value: Math.round(this.cfg.danmakuMergeRate * 100), min: 5, max: 35, step: 5 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.danmakuMergeRate = Math.round(v) / 100; });
                })
            }
          }.width('100%')

          // 2. 关键词 / 正则屏蔽 & 导入导出
          Column({ space: 8 }) {
            Row() {
              Text('关键词 / 正则屏蔽').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text('导出规则')
                .fontSize(11)
                .fontColor(Tokens.accent)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => { this.exportRulesJson(); })
            }.width('100%')

            Row({ space: 8 }) {
              TextInput({ text: this.wordInput, placeholder: '普通词或 /正则/i ...' })
                .layoutWeight(1)
                .height(36)
                .fontSize(Tokens.fsFoot)
                .placeholderFont({ size: Tokens.fsFoot })
                .maxFontScale(1.15)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .caretColor(Tokens.accent)
                .backgroundColor(Tokens.surface2)
                .borderRadius(Tokens.rPill)
                .padding({ left: 12, right: 12, top: 0, bottom: 0 })
                .onChange((v: string) => { this.wordInput = v; })
              Text('添加')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .onClick(() => {
                  const w: string = this.wordInput.trim();
                  if (w !== '' && this.cfg.danmakuBlockedWords.indexOf(w) < 0) {
                    Haptics.tick();
                    this.wordInput = '';
                    this.mutate((c: AppSettings) => {
                      c.danmakuBlockedWords = c.danmakuBlockedWords.concat([w]);
                    });
                  }
                })
            }.width('100%')

            Row({ space: 8 }) {
              TextInput({ text: this.ruleJsonInput, placeholder: '粘贴规则 JSON 批量导入...' })
                .layoutWeight(1)
                .height(34)
                .fontSize(12)
                .placeholderFont({ size: 12 })
                .maxFontScale(1.15)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .caretColor(Tokens.accent)
                .backgroundColor(Tokens.surface2)
                .borderRadius(Tokens.rPill)
                .padding({ left: 12, right: 12, top: 0, bottom: 0 })
                .onChange((v: string) => { this.ruleJsonInput = v; })
              Text('导入')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .onClick(() => { this.importRulesJson(); })
            }.width('100%')

            if (this.cfg.danmakuBlockedHashes.length > 0) {
              Row({ space: 8 }) {
                Text('已点选屏蔽发送者：' + this.cfg.danmakuBlockedHashes.length + ' 人')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                Blank()
                Text('清空')
                  .fontSize(11)
                  .fontColor(Tokens.err)
                  .onClick(() => {
                    Haptics.soft();
                    this.mutate((c: AppSettings) => { c.danmakuBlockedHashes = []; });
                    Toast.ok('已清空弹幕发送者屏蔽列表');
                  })
              }.width('100%')
            }

            if (this.cfg.danmakuBlockedWords.length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.cfg.danmakuBlockedWords, (kw: string) => {
                  Row({ space: 4 }) {
                    Text(kw).fontSize(11.5).fontColor(Tokens.fg)
                    SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
                  }
                  .padding({ left: 10, right: 8, top: 5, bottom: 5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    Haptics.soft();
                    this.mutate((c: AppSettings) => {
                      c.danmakuBlockedWords = c.danmakuBlockedWords.filter((item: string) => item !== kw);
                    });
                  })
                }, (kw: string) => kw)
              }.width('100%')
            }
          }.width('100%')
        } else {
          // 直播专属自定义 tab
          Column({ space: 10 }) {
            Text('直播飘屏独立区域').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              DanmakuChipButton({
                label: '跟随全局',
                active: this.cfg.danmakuLiveArea <= 0,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuLiveArea = 0; });
                }
              })
              ForEach(DANMAKU_AREA_CHOICES, (item: DanmakuAreaChoice) => {
                DanmakuChipButton({
                  label: item.label,
                  active: this.cfg.danmakuLiveArea > 0 && Math.abs(this.cfg.danmakuLiveArea - item.ratio) < 0.04,
                  onTap: () => {
                    this.mutate((c: AppSettings) => { c.danmakuLiveArea = item.ratio; });
                  }
                })
              }, (item: DanmakuAreaChoice) => 'larea_' + item.ratio)
            }.width('100%')

            Text('直播飘屏与聊天流选项').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              DanmakuChipButton({
                label: '飘屏显示发送者昵称',
                active: this.cfg.danmakuLiveShowUser,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuLiveShowUser = !c.danmakuLiveShowUser; });
                }
              })
              DanmakuChipButton({
                label: '全屏浮显醒目留言 SC',
                active: this.cfg.danmakuLiveShowScBanner,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuLiveShowScBanner = !c.danmakuLiveShowScBanner; });
                }
              })
              DanmakuChipButton({
                label: '聊天流显示粉丝牌',
                active: this.cfg.danmakuLiveShowMedal,
                onTap: () => {
                  this.mutate((c: AppSettings) => { c.danmakuLiveShowMedal = !c.danmakuLiveShowMedal; });
                }
              })
            }.width('100%')

            Row() {
              Text('聊天流文字字号').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.danmakuLiveChatFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }.width('100%')
            Slider({ value: this.cfg.danmakuLiveChatFontSize, min: 11, max: 18, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.danmakuLiveChatFontSize = Math.round(v); });
              })
          }.width('100%')
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 2, bottom: Math.max(24, this.bottomInset + 14) })
    }
    .width('100%')
    .height('auto')
  }
}
