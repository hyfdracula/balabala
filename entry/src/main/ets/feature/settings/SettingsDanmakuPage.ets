import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AiClientApi } from '../../core/api/AiClientApi';
import { SettingsSimpleModeExpandBar } from './SettingsModeSwitcherCard';
import {
  CustomFontImportResult,
  DANMAKU_FONT_CUSTOM,
  DANMAKU_FONT_DEFAULT,
  DANMAKU_FONT_HARMONY_SANS,
  DANMAKU_FONT_MONOSPACE,
  DANMAKU_FONT_SERIF,
  DanmakuFontManager,
  danmakuFontDisplayLabel
} from '../../core/danmaku/DanmakuFontManager';
import {
  STORY_DANMAKU_FONT_SCALE_FOLLOW,
  formatStoryDanmakuFontScaleSummary,
  normalizeStoryDanmakuFontScale,
  resolveEffectiveDanmakuFontScale
} from '../../core/danmaku/DanmakuFontScaleRules';
import { DanmakuPreviewCard, danmakuAreaShortLabel } from '../../core/danmaku/DanmakuSettingsPanel';
import {
  AppSettings,
  PrefsStore,
  applyDanmakuPresetTo,
  detectDanmakuPreset,
  resetDanmakuDefaultsTo
} from '../../core/storage/PrefsStore';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import { clonePlayerControlLayout } from '../player/PlayerControlLayout';
import {
  SUBTITLE_ALIGN_CHOICES,
  SUBTITLE_BG_COLORS,
  SUBTITLE_FS_POS_QUICKS,
  SUBTITLE_PRESETS,
  SUBTITLE_STROKE_CHOICES,
  SUBTITLE_TEXT_COLORS,
  SUBTITLE_WEIGHT_CHOICES,
  SubtitleChoice,
  SubtitleColorChoice,
  SubtitlePosQuickChoice,
  SubtitlePresetChoice,
  SubtitlePreviewCard,
  applySubtitlePresetTo,
  detectSubtitlePreset,
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  resetSubtitleStyleDefaultsTo,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeShortLabel
} from '../player/PlayerSubtitleSheet';
import {
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';
import {
  UnifiedRuleRowItem,
  buildUnifiedRuleRows,
  filterUnifiedRuleRows,
  formatListCountLabel,
  resolveListSheetMaxHeightVp,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView
} from './UpListWidgets';

const DM_AREA_OPTS: PickOption[] = [
  { id: '0.17', label: '1/6 屏（极简顶栏）', desc: '仅最顶部 1~2 行展示，最大程度保留画面' },
  { id: '0.25', label: '1/4 屏', desc: '顶部少量区域显示，视野干净不挡脸' },
  { id: '0.35', label: '1/3 屏（默认）', desc: '黄金观感比例，兼顾互动与主体视野' },
  { id: '0.5', label: '半屏', desc: '上半屏展示，适合中密弹幕互动' },
  { id: '0.75', label: '3/4 屏', desc: '大部分区域展示弹幕' },
  { id: '1', label: '满屏', desc: '全屏铺满弹幕氛围' }
];

const DM_LIVE_AREA_OPTS: PickOption[] = [
  { id: '0', label: '跟随全局设置（默认）', desc: '与视频弹幕保持一致的显示区域比例' },
  { id: '0.17', label: '1/6 屏（极简顶栏）', desc: '仅直播画面最顶部少量飘屏' },
  { id: '0.25', label: '1/4 屏', desc: '顶部四分之一区域展示直播飘屏' },
  { id: '0.35', label: '1/3 屏', desc: '顶部三分之一区域展示直播飘屏' },
  { id: '0.5', label: '半屏', desc: '上半屏展示直播飘屏' },
  { id: '0.75', label: '3/4 屏', desc: '四分之三区域展示直播飘屏' },
  { id: '1', label: '满屏', desc: '直播全屏铺满飘屏弹幕' }
];

const DM_STROKE_OPTS: PickOption[] = [
  { id: 'outline', label: '经典描边（默认）', desc: '精细圆角轮廓线，明暗场景都清晰锐利' },
  { id: 'shadow', label: '柔和阴影', desc: '无硬黑边，呈现电影字幕般的自然投影' },
  { id: 'both', label: '描边 + 阴影', desc: '双重增强对比度，极亮画面也能清晰辨识' },
  { id: 'none', label: '极简无描边', desc: '纯文字最轻盈，遮挡感最低' }
];

const DM_WEIGHT_OPTS: PickOption[] = [
  { id: 'normal', label: '常规纤细', desc: '轻量清爽，适合小字号高频弹幕' },
  { id: 'medium', label: '精致中等（默认）', desc: '均衡易读，贴合官方视觉比例' },
  { id: 'bold', label: '醒目加粗', desc: '厚重突出，适合大屏或高能氛围' }
];

const DM_FONT_PRESET_OPTS: PickOption[] = [
  { id: DANMAKU_FONT_DEFAULT, label: '跟随系统默认', desc: '沿用系统当前默认字体（与全局界面一致）' },
  { id: DANMAKU_FONT_HARMONY_SANS, label: '鸿蒙黑体（HarmonyOS Sans）', desc: '固定以鸿蒙黑体渲染弹幕，清晰高对比且不影响应用与系统全局字体' },
  { id: DANMAKU_FONT_SERIF, label: '衬线体（Serif）', desc: '古风、纪录片与文艺类视频观感柔和典雅' },
  { id: DANMAKU_FONT_MONOSPACE, label: '等宽体（Monospace）', desc: '字符对齐规整，适合代码、数据与紧凑节奏弹幕' }
];

const DM_DENSITY_OPTS: PickOption[] = [
  { id: 'sparse', label: '精简防遮挡', desc: '同屏上限约 18 条，拉大行内间距不挡画面' },
  { id: 'balanced', label: '适中清爽（默认）', desc: '同屏上限约 36 条，兼顾流畅与氛围' },
  { id: 'dense', label: '密集互动', desc: '同屏上限约 65 条，呈现丰富互动' },
  { id: 'unlimited', label: '不限制密度', desc: '高能名场面全量放行（同屏上限 100 条）' }
];

const HIGH_ENERGY_OPTS: PickOption[] = [
  { id: 'auto', label: '官方优先 + 本地高斯兜底（默认）', desc: '有官方高能曲线优先显示官方，缺失时按弹幕密度本地生成' },
  { id: 'official', label: '仅官方高能进度条', desc: '仅在 B 站下发官方看点曲线时展示' },
  { id: 'gaussian', label: '强制本地高斯密度曲线', desc: '始终根据已加载弹幕的时间分布生成高能波纹' },
  { id: 'off', label: '关闭高能进度条', desc: '隐藏进度条上方高能波纹' }
];

const SUB_PREF_OPTS: PickOption[] = [
  { id: 'zh', label: '优先中文（默认）', desc: '仅自动挂载中文 CC / AI 字幕，无中文轨时不自动显示外语字幕' },
  { id: 'zh_fallback', label: '优先中文，无中文时回退首轨', desc: '存在中文轨时优先挂载中文，无中文轨时自动挂载接口首条外语字幕' },
  { id: 'first', label: '自动加载首轨', desc: '不限语言，自动挂载接口返回的首条字幕' },
  { id: 'manual', label: '仅手动开启', desc: '进入视频不自动拉取字幕，需在工具箱内手动选择' }
];

const SUB_BTN_MODE_OPTS: PickOption[] = [
  { id: 'all', label: '全部画面显示（含竖屏半屏，默认）', desc: '竖屏半屏、横屏全屏与平板分栏均直接展示 AI 字幕控件按钮，无需进入「更多」二级菜单' },
  { id: 'fullscreen', label: '仅全屏与宽屏显示', desc: '仅在全屏与宽屏分栏展示 AI 字幕按钮，竖屏半屏保持精简顶栏' },
  { id: 'has_sub', label: '仅含字幕 / 可转写视频显示', desc: '仅当当前视频含官方字幕轨或已配置语音转写 API 时显示按钮' },
  { id: 'off', label: '隐藏控件按钮', desc: '不在播放控件栏展示字幕按钮，仅在「更多」工具箱中切换' }
];

const SUB_BTN_TAP_OPTS: PickOption[] = [
  { id: 'toggle', label: '单击一键开关（长按选轨与样式，默认）', desc: '轻点播放控件 AI 字幕按钮直接开/关字幕（无官方轨时自动打开面板），长按打开选轨与样式' },
  { id: 'menu', label: '单击打开字幕面板（长按一键开关）', desc: '轻点打开字幕轨与样式面板，长按控件按钮一键开/关字幕' }
];

function optLabelOf(list: PickOption[], id: string): string {
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      return list[i].label;
    }
  }
  return list.length > 0 ? list[0].label : '';
}

function areaIdOf(ratio: number, allowFollow: boolean): string {
  if (allowFollow && ratio <= 0) {
    return '0';
  }
  if (ratio <= 0.2) {
    return '0.17';
  }
  if (ratio <= 0.29) {
    return '0.25';
  }
  if (ratio <= 0.42) {
    return '0.35';
  }
  if (ratio <= 0.62) {
    return '0.5';
  }
  if (ratio <= 0.88) {
    return '0.75';
  }
  return '1';
}

/**
 * 弹幕与字幕设置二级页：
 * - 顶部自带所见即所得实时预览画布与 3 套场景预设（极简观影 / 标准清爽 / 热烈互动）+ 一键重置；
 * - 弹幕精细外观（50%~160% 字号 / 顶部边距 / 描边阴影风格与强度 / 字重 / 同屏密度 / 区域 / 自适应字号 / 纯白模式）；
 * - 直播弹幕专属定制（独立飘屏区域 / 显示昵称 / 全屏 SC 浮窗 / 聊天流字号与粉丝牌）；
 * - 智能权重分级、Pakku 合并缩放、正则屏蔽词与 JSON 批量导入导出；
 * - 双语字幕偏好与独立样式。
 */
@Component
export struct SettingsDanmakuPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_danmaku');
  @Prop anchorId: string = '';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onExternalRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = ''; // 'area' | 'liveArea' | 'stroke' | 'weight' | 'font' | 'density' | 'highEnergy' | 'subPref' | 'blockWords'
  @State private sheetOpen: boolean = false;
  @State private importingFont: boolean = false;
  @State private wordDraft: string = '';
  @State private wordSearchOpen: boolean = false;
  @State private wordSearchQuery: string = '';
  @State private jsonDraft: string = '';
  @State private highlightAnchor: string = '';
  @State private entered: boolean = true;

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onExternalRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.wordDraft = '';
    this.jsonDraft = '';
    this.sheetOpen = true;
  }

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
    this.save((c: AppSettings) => {
      c.danmakuFontFamily = DANMAKU_FONT_CUSTOM;
      c.danmakuCustomFontPath = res.relativePath;
      c.danmakuCustomFontName = res.displayName;
    });
    this.sheetOpen = false;
    Haptics.success();
    Toast.ok('已应用自定义弹幕字体：' + res.displayName);
  }

  private clearCustomDanmakuFont(): void {
    Haptics.soft();
    DanmakuFontManager.clearCustomFontFiles();
    this.save((c: AppSettings) => {
      if (c.danmakuFontFamily === DANMAKU_FONT_CUSTOM) {
        c.danmakuFontFamily = DANMAKU_FONT_DEFAULT;
      }
      c.danmakuCustomFontPath = '';
      c.danmakuCustomFontName = '';
    });
    Toast.info('已清除本地导入的弹幕字体');
  }

  private addBlockWord(): void {
    const w: string = this.wordDraft.trim();
    if (w === '') {
      return;
    }
    if (this.cfg.danmakuBlockedWords.indexOf(w) < 0) {
      this.save((c: AppSettings) => {
        c.danmakuBlockedWords = c.danmakuBlockedWords.concat([w]);
      });
      Haptics.tick();
    }
    this.wordDraft = '';
  }

  private exportRulesJson(): void {
    const payload: Record<string, Object> = {
      'danmakuBlockedWords': this.cfg.danmakuBlockedWords,
      'danmakuBlockedHashes': this.cfg.danmakuBlockedHashes,
      'danmakuMergeDup': this.cfg.danmakuMergeDup,
      'danmakuMergeScaleOn': this.cfg.danmakuMergeScaleOn,
      'danmakuMergeThreshold': this.cfg.danmakuMergeThreshold,
      'danmakuMergeRate': this.cfg.danmakuMergeRate
    };
    if (Format.copyText(JSON.stringify(payload, null, 2))) {
      Haptics.success();
      Toast.ok('已复制弹幕屏蔽规则 JSON 到剪贴板');
    }
  }

  private importRulesJson(): void {
    const raw: string = this.jsonDraft.trim();
    if (raw === '') {
      Toast.info('请先粘贴弹幕规则 JSON');
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const rawWords = parsed['danmakuBlockedWords'];
      const rawHashes = parsed['danmakuBlockedHashes'];
      let added: number = 0;
      this.save((c: AppSettings) => {
        if (Array.isArray(rawWords)) {
          const nextW: string[] = c.danmakuBlockedWords.slice();
          for (let i = 0; i < rawWords.length; i++) {
            const w: string = String(rawWords[i] ?? '').trim();
            if (w !== '' && nextW.indexOf(w) < 0) {
              nextW.push(w);
              added += 1;
            }
          }
          c.danmakuBlockedWords = nextW;
        }
        if (Array.isArray(rawHashes)) {
          const nextH: string[] = c.danmakuBlockedHashes.slice();
          for (let i = 0; i < rawHashes.length; i++) {
            const h: string = String(rawHashes[i] ?? '').trim();
            if (h !== '' && nextH.indexOf(h) < 0) {
              nextH.push(h);
              added += 1;
            }
          }
          c.danmakuBlockedHashes = nextH;
        }
      });
      this.jsonDraft = '';
      Haptics.success();
      Toast.ok('已导入 ' + added + ' 条弹幕规则');
    } catch (_e) {
      Haptics.warn();
      Toast.err('JSON 格式无效，请检查内容');
    }
  }

  @Builder
  dmSheet() {
    if (this.sheetKind === 'area') {
      OptionSheetContent({
        title: '弹幕显示区域',
        options: DM_AREA_OPTS,
        selectedId: areaIdOf(this.cfg.danmakuArea, false),
        onPick: (id: string) => {
          const v: number = Number(id);
          this.save((c: AppSettings) => { c.danmakuArea = Number.isFinite(v) ? v : 0.35; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'liveArea') {
      OptionSheetContent({
        title: '直播飘屏独立显示区域',
        options: DM_LIVE_AREA_OPTS,
        selectedId: areaIdOf(this.cfg.danmakuLiveArea, true),
        onPick: (id: string) => {
          const v: number = Number(id);
          this.save((c: AppSettings) => { c.danmakuLiveArea = Number.isFinite(v) ? v : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'stroke') {
      OptionSheetContent({
        title: '弹幕描边与阴影风格',
        options: DM_STROKE_OPTS,
        selectedId: this.cfg.danmakuStrokeStyle,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.danmakuStrokeStyle = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'weight') {
      OptionSheetContent({
        title: '弹幕字体粗细',
        options: DM_WEIGHT_OPTS,
        selectedId: this.cfg.danmakuFontWeight,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.danmakuFontWeight = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'font') {
      Column({ space: 10 }) {
        Text('自定义弹幕字体')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Text('仅作用于视频、直播与竖屏连刷弹幕渲染，完全不影响应用界面与系统全局字体。')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .lineHeight(18)
          .width('100%')

        Column({ space: 6 }) {
          ForEach(DM_FONT_PRESET_OPTS, (opt: PickOption) => {
            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.danmakuFontFamily === opt.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.cfg.danmakuFontFamily === opt.id ? Tokens.accent : Tokens.fg)
                if (opt.desc !== undefined && opt.desc !== '') {
                  Text(opt.desc)
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .lineHeight(16)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.cfg.danmakuFontFamily === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.danmakuFontFamily === opt.id ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => { c.danmakuFontFamily = opt.id; });
              this.sheetOpen = false;
            })
          }, (opt: PickOption) => 'dmf_opt_' + opt.id + '_' + (this.cfg.danmakuFontFamily === opt.id ? '1' : '0'))

          if (this.cfg.danmakuCustomFontPath !== '') {
            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Text('自定义字体 · ' + (this.cfg.danmakuCustomFontName !== '' ? this.cfg.danmakuCustomFontName : '已导入'))
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.danmakuFontFamily === DANMAKU_FONT_CUSTOM ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.cfg.danmakuFontFamily === DANMAKU_FONT_CUSTOM ? Tokens.accent : Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text('已导入至应用沙箱，仅用于弹幕画布渲染')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.cfg.danmakuFontFamily === DANMAKU_FONT_CUSTOM) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.danmakuFontFamily === DANMAKU_FONT_CUSTOM ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              if (DanmakuFontManager.ensureCustomFontLoaded(this.cfg.danmakuCustomFontPath)) {
                this.save((c: AppSettings) => { c.danmakuFontFamily = DANMAKU_FONT_CUSTOM; });
                this.sheetOpen = false;
              } else {
                Toast.err('已导入的字体文件丢失，请重新导入');
              }
            })
          }
        }
        .width('100%')

        Row({ space: 10 }) {
          Text(this.importingFont ? '正在导入字体...' : (this.cfg.danmakuCustomFontPath !== '' ? '更换本地字体 (TTF/OTF/TTC)' : '导入本地字体文件 (TTF/OTF/TTC)'))
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              void this.importCustomDanmakuFont();
            })
          if (this.cfg.danmakuCustomFontPath !== '') {
            Text('清除')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.err)
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.clearCustomDanmakuFont();
              })
          }
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'density') {
      OptionSheetContent({
        title: '同屏弹幕密度',
        options: DM_DENSITY_OPTS,
        selectedId: this.cfg.danmakuDensity,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.danmakuDensity = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'highEnergy') {
      OptionSheetContent({
        title: '高能进度条来源',
        options: HIGH_ENERGY_OPTS,
        selectedId: this.cfg.danmakuHighEnergyMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.danmakuHighEnergyMode = id;
            c.danmakuGaussianCurve = id === 'auto' || id === 'gaussian';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subPref') {
      OptionSheetContent({
        title: '自动字幕选择偏好',
        options: SUB_PREF_OPTS,
        selectedId: this.cfg.subtitlePref,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.subtitlePref = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subBtnMode') {
      OptionSheetContent({
        title: '播放控件显示 AI 字幕按钮',
        options: SUB_BTN_MODE_OPTS,
        selectedId: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            const nextMode: string = normalizeSubtitleBtnMode(id);
            c.playerSubtitleBtnMode = nextMode;
            if (nextMode !== 'off' && c.playerLayout.subtitleBtnPos === 'hidden') {
              c.playerLayout = clonePlayerControlLayout(c.playerLayout);
              c.playerLayout.subtitleBtnPos = 'auto';
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subBtnTapMode') {
      OptionSheetContent({
        title: 'AI 字幕按钮点击方式',
        options: SUB_BTN_TAP_OPTS,
        selectedId: normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerSubtitleBtnTapMode = normalizeSubtitleBtnTapMode(id); });
          this.sheetOpen = false;
        }
      })
    } else {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text('弹幕屏蔽词 / 正则管理')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (shouldShowListSearchToggle(this.danmakuRuleRowsAll().length, this.wordSearchOpen)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.wordSearchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('danmaku_kw_search_toggle')
            .accessibilityText('搜索弹幕屏蔽词')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.wordSearchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.wordSearchOpen = !this.wordSearchOpen;
              if (!this.wordSearchOpen) {
                this.wordSearchQuery = '';
              }
            })
          }
          Text('导出 JSON')
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
            .onClick(() => { this.exportRulesJson(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.wordSearchOpen) {
          UnifiedListSearchBar({
            query: this.wordSearchQuery,
            placeholder: '搜索弹幕屏蔽词或正则...',
            inputId: 'danmaku_kw_search_input',
            onQueryChange: (v: string) => { this.wordSearchQuery = v; },
            onClear: () => { this.wordSearchQuery = ''; }
          })
        } else {
          Row({ space: 8 }) {
            TextInput({ text: this.wordDraft, placeholder: '普通关键词或 /正则/i ...' })
              .layoutWeight(1)
              .height(38)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .backgroundColor(this.pal.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => { this.wordDraft = v; })
              .onSubmit(() => { this.addBlockWord(); })
            Text('添加')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
              .onClick(() => { this.addBlockWord(); })
          }
          .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.jsonDraft, placeholder: '粘贴弹幕规则 JSON 批量导入...' })
              .layoutWeight(1)
              .height(36)
              .fontSize(12)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .backgroundColor(this.pal.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => { this.jsonDraft = v; })
            Text('导入')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
              .onClick(() => { this.importRulesJson(); })
          }
          .width('100%')
        }

        Column() {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.doc_text_badge_nosign'))
              .fontSize(17)
              .fontColor([this.pal.accent])
              .flexShrink(0)
            Text('已添加弹幕屏蔽词')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .layoutWeight(1)
            Text(formatListCountLabel(
              this.danmakuRuleRowsFiltered().length,
              this.danmakuRuleRowsAll().length,
              '条',
              this.wordSearchQuery
            ))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.danmakuRuleRowsAll().length === 0) {
            this.sheetCardDivider()
            Text('暂无弹幕屏蔽词；支持 /广告|剧透/i 格式的正则表达式')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .lineHeight(18)
              .width('100%')
              .padding(14)
          } else if (this.danmakuRuleRowsFiltered().length === 0) {
            this.sheetCardDivider()
            Text('未找到匹配「' + this.wordSearchQuery.trim() + '」的弹幕屏蔽词')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .width('100%')
              .padding(14)
          } else {
            Scroll() {
              Column() {
                ForEach(this.danmakuRuleRowsFiltered(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.sheetCardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      inSheet: true,
                      actionLabel: '移除',
                      removeBtnId: 'danmaku_rule_remove_' + row.text,
                      onRemove: () => {
                        Haptics.soft();
                        this.save((c: AppSettings) => {
                          c.danmakuBlockedWords = c.danmakuBlockedWords.filter((w: string) => w.trim() !== row.text);
                        });
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({
              maxHeight: resolveListSheetMaxHeightVp(this.winHeightVp, false, this.wordSearchOpen)
            })
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }
        }
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
  }

  private danmakuRuleRowsAll(): UnifiedRuleRowItem[] {
    return buildUnifiedRuleRows(this.cfg.danmakuBlockedWords, 'danmaku_kw');
  }

  private danmakuRuleRowsFiltered(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.danmakuRuleRowsAll(), this.wordSearchQuery);
  }

  @Builder
  sheetCardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '弹幕与字幕',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 实时效果预览与快捷场景预设卡
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.wand_and_stars'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_preview', 0),
                  glyphSize: 20,
                  slotSize: 22
                })
                Text('弹幕实时预览与场景预设')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              DanmakuPreviewCard({
                opacityLevel: this.cfg.danmakuOpacity,
                fontScale: this.cfg.danmakuFontScale,
                displayArea: this.cfg.danmakuArea,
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
                isLive: false,
                liveShowUser: false,
                cardHeight: 104
              })

              Row({ space: 8 }) {
                Text('极简观影')
                  .fontSize(12)
                  .fontWeight(detectDanmakuPreset(this.cfg) === 'minimal' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(detectDanmakuPreset(this.cfg) === 'minimal' ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(detectDanmakuPreset(this.cfg) === 'minimal' ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { applyDanmakuPresetTo(c, 'minimal'); });
                    Toast.info('已应用「极简观影」预设');
                  })
                Text('标准清爽')
                  .fontSize(12)
                  .fontWeight(detectDanmakuPreset(this.cfg) === 'clean' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(detectDanmakuPreset(this.cfg) === 'clean' ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(detectDanmakuPreset(this.cfg) === 'clean' ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { applyDanmakuPresetTo(c, 'clean'); });
                    Toast.info('已应用「标准清爽」预设');
                  })
                Text('热烈互动')
                  .fontSize(12)
                  .fontWeight(detectDanmakuPreset(this.cfg) === 'lively' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(detectDanmakuPreset(this.cfg) === 'lively' ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(detectDanmakuPreset(this.cfg) === 'lively' ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { applyDanmakuPresetTo(c, 'lively'); });
                    Toast.info('已应用「热烈互动」预设');
                  })
                Text('重置')
                  .fontSize(12)
                  .fontColor(Tokens.dim)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.soft();
                    this.save((c: AppSettings) => { resetDanmakuDefaultsTo(c); });
                    Toast.info('已恢复弹幕默认样式');
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dm_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dm_preview')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dm_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dm_preview', n); })

            SettingsGroupTitle({
              label: '弹幕显示与排版',
              entered: this.entered,
              distanceVp: this.cardDist('g_dm_display', 160)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dm_display', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.ellipsis_message_fill'),
                title: '默认开启弹幕',
                subtitle: '进入视频与直播页默认展示弹幕画布',
                isOn: this.cfg.danmakuOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuOn = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.hand_tap'),
                title: '点击弹幕弹出操作菜单',
                subtitle: '开启后轻点画面弹幕可点赞、复制或屏蔽；关闭后点到弹幕不弹出更多操作',
                isOn: this.cfg.danmakuClickEnabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuClickEnabled = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: 'Story 纯净模式显示弹幕',
                subtitle: '进入 Story 竖屏纯净沉浸模式时保留弹幕飘屏（需同时开启竖屏弹幕）',
                isOn: this.cfg.storyPureShowDanmaku,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storyPureShowDanmaku = v; }); }
              })
                .id('settings_story_pure_show_danmaku_toggle')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_width'),
                  title: '小窗 / 全屏自适应字号',
                  subtitle: '窗口播放自动微缩防挡画面，横竖屏全屏保持字号统一，平板大屏自动舒展',
                  isOn: this.cfg.danmakuAdaptiveSize,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuAdaptiveSize = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.paintpalette_slash'),
                  title: '统一纯白弹幕文字',
                  subtitle: '保留全部弹幕内容但统一渲染为纯白色，减少花哨色彩干扰',
                  isOn: this.cfg.danmakuUniformWhite,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuUniformWhite = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_bottom'),
                  title: '底部弹幕自动避让字幕',
                  subtitle: '开启 CC / AI 字幕或显示进度条时，底部弹幕自动上抬不重叠',
                  isOn: this.cfg.danmakuBottomAvoidSub,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBottomAvoidSub = v; }); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.textformat'),
                title: '弹幕字体（独立于全局字体）',
                subtitle: '支持鸿蒙黑体、衬线/等宽预设或导入本地 TTF/OTF/TTC 字体，不影响全局字体',
                valueText: danmakuFontDisplayLabel(this.cfg.danmakuFontFamily, this.cfg.danmakuCustomFontName),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onTap: () => { this.openSheet('font'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.rectangle_split_2x1'),
                title: '弹幕显示区域',
                subtitle: '控制弹幕在画面顶部占用的高度范围（1/6 屏 ~ 满屏）',
                valueText: danmakuAreaShortLabel(this.cfg.danmakuArea),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onTap: () => { this.openSheet('area'); }
              })
                .id('settings_danmaku_area_row')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.align_top'),
                title: '弹幕避让顶部控制栏',
                subtitle: '默认关闭，弹幕固定按显示区域与顶部边距停留在顶部；开启后唤出顶栏时自动下移防文字重叠',
                isOn: this.cfg.danmakuAvoidTopControls,
                showNewBadge: isSettingNewBadgeActive('danmaku_top_avoid', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_danmaku_top_avoid',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dm_display', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuAvoidTopControls = v; }); }
              })
                .id('settings_danmaku_avoid_top_controls_toggle')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.shadow'),
                  title: '描边与阴影风格',
                  valueText: optLabelOf(DM_STROKE_OPTS, this.cfg.danmakuStrokeStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onTap: () => { this.openSheet('stroke'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.bold'),
                  title: '字体粗细',
                  valueText: optLabelOf(DM_WEIGHT_OPTS, this.cfg.danmakuFontWeight),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onTap: () => { this.openSheet('weight'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '同屏弹幕密度',
                  valueText: optLabelOf(DM_DENSITY_OPTS, this.cfg.danmakuDensity),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onTap: () => { this.openSheet('density'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.waveform'),
                  title: '高能进度条',
                  subtitle: this.cfg.hidePlayerProgressBar
                    ? '当前已在「播放设置」完全隐藏播放进度条，恢复进度条后高能曲线生效'
                    : '选择官方高能曲线或本地高斯弹幕密度曲线',
                  valueText: this.cfg.hidePlayerProgressBar
                    ? '进度条已隐藏'
                    : optLabelOf(HIGH_ENERGY_OPTS, this.cfg.danmakuHighEnergyMode),
                  showArrow: false,
                  disabled: this.cfg.hidePlayerProgressBar,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onTap: () => { this.openSheet('highEnergy'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.smal_window_playback'),
                  title: '画中画小窗不加载弹幕',
                  subtitle: '开启系统画中画与应用内小窗时自动隐藏弹幕，关闭后小窗同步显示弹幕',
                  isOn: this.cfg.pipHideDanmaku,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_display', 200),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.pipHideDanmaku = v; }); }
                })
                  .id('settings_pip_hide_danmaku_toggle')
              }
              SettingsDivider()

              // 字号 / 顶部边距 / 描边强度 / 不透明度 / 行高 / 速度 滑条组
              Column({ space: 6 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.textformat_size_square'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dm_display', 200),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('弹幕字号缩放').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(Math.round(this.cfg.danmakuFontScale * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: Math.round(this.cfg.danmakuFontScale * 100), min: 50, max: 160, step: 5 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.danmakuFontScale = Math.round(v) / 100; });
                  })

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dm_display', 200),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('Story 竖屏弹幕字号')
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.cfg.storyDanmakuFontScale > 0) {
                    Text('恢复跟随')
                      .id('settings_story_danmaku_font_scale_follow_btn')
                      .fontSize(11)
                      .fontColor(Tokens.fg)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tick();
                        this.save((c: AppSettings) => { c.storyDanmakuFontScale = STORY_DANMAKU_FONT_SCALE_FOLLOW; });
                        Toast.info('Story 弹幕字号已恢复跟随全局');
                      })
                  }
                  Text(formatStoryDanmakuFontScaleSummary(this.cfg.danmakuFontScale, this.cfg.storyDanmakuFontScale))
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                    .flexShrink(0)
                }.width('100%').alignItems(VerticalAlign.Center)
                Text('默认与常规全屏统一；拖动滑块可单独调节 Story 竖屏字号')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                Slider({
                  value: Math.round(resolveEffectiveDanmakuFontScale(
                    this.cfg.danmakuFontScale,
                    this.cfg.storyDanmakuFontScale,
                    true
                  ) * 100),
                  min: 50,
                  max: 160,
                  step: 5
                })
                  .id('settings_story_danmaku_font_scale_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    const nextScale: number = Math.round(v) / 100;
                    const curEffective: number = resolveEffectiveDanmakuFontScale(
                      this.cfg.danmakuFontScale,
                      this.cfg.storyDanmakuFontScale,
                      true
                    );
                    if (Math.abs(nextScale - curEffective) < 0.005) {
                      return;
                    }
                    this.save((c: AppSettings) => { c.storyDanmakuFontScale = normalizeStoryDanmakuFontScale(nextScale); });
                  })

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.align_top'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dm_display', 200),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('顶部起始边距（越小越靠上）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(this.cfg.danmakuTopMargin + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: this.cfg.danmakuTopMargin, min: 0, max: 48, step: 2 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.danmakuTopMargin = Math.round(v); });
                  })

                if (!this.simpleSettingsMode) {
                  if (this.cfg.danmakuStrokeStyle !== 'none') {
                    Row({ space: 8 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.paintbrush_pointed'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_dm_display', 200),
                        glyphSize: 20,
                        slotSize: 22
                      })
                      Text('描边 / 阴影强度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                      Blank()
                      Text(this.cfg.danmakuStrokeWidth.toFixed(1)).fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%').alignItems(VerticalAlign.Center)
                    Slider({ value: Math.round(this.cfg.danmakuStrokeWidth * 10), min: 5, max: 30, step: 1 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.danmakuStrokeWidth = Math.round(v) / 10; });
                      })
                  }
                }

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.circle_lefthalf_inset_filled'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dm_display', 200),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('弹幕不透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(Math.round(this.cfg.danmakuOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: Math.round(this.cfg.danmakuOpacity * 100), min: 15, max: 100, step: 5 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.danmakuOpacity = Math.round(v) / 100; });
                  })

                if (!this.simpleSettingsMode) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.adapt_window_height'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_dm_display', 200),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('弹幕行高倍率').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuLineHeight.toFixed(2) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: Math.round(this.cfg.danmakuLineHeight * 20), min: 21, max: 40, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuLineHeight = Math.round(v) / 20; });
                    })

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.gauge_with_dots_needle_33percent'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_dm_display', 200),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('弹幕滚动速度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuSpeed.toFixed(1) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: Math.round(this.cfg.danmakuSpeed * 10), min: 5, max: 20, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuSpeed = Math.round(v) / 10; });
                    })
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dm_display', this.winWidthVp, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dm_display', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dm_display')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dm_display', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_dm_display', n);
              this.recordAnchor('dm_display', n);
            })

            if (!this.simpleSettingsMode) {
              SettingsGroupTitle({
                label: '直播弹幕专属设置',
                entered: this.entered,
                distanceVp: this.cardDist('g_dm_live', 360)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dm_live', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.dot_radiowaves_left_and_right'),
                  title: '直播飘屏独立区域',
                  subtitle: '为直播画面单独指定弹幕占比，不影响普通视频',
                  valueText: danmakuAreaShortLabel(this.cfg.danmakuLiveArea),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_live', 400),
                  onTap: () => { this.openSheet('liveArea'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.person'),
                  title: '飘屏显示发送者昵称',
                  subtitle: '在直播画面飘过的弹幕前附加观众昵称',
                  isOn: this.cfg.danmakuLiveShowUser,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_live', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuLiveShowUser = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.AI_message'),
                  title: '全屏浮显醒目留言（SC）',
                  subtitle: '横竖屏全屏观看直播时，左下角轻盈浮现最新醒目留言',
                  isOn: this.cfg.danmakuLiveShowScBanner,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_live', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuLiveShowScBanner = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.star'),
                  title: '直播聊天流显示粉丝牌',
                  subtitle: '关闭后下半区互动聊天列表更简洁紧凑',
                  isOn: this.cfg.danmakuLiveShowMedal,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_live', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuLiveShowMedal = v; }); }
                })
                SettingsDivider()
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.textformat_size_square'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_dm_live', 400),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('直播聊天流字号').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuLiveChatFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.danmakuLiveChatFontSize, min: 11, max: 18, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuLiveChatFontSize = Math.round(v); });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dm_live', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_dm_live')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_dm_live', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dm_live', n); })

              SettingsGroupTitle({
                label: 'Pakku 弹幕聚合与类型屏蔽',
                entered: this.entered,
                distanceVp: this.cardDist('g_dm_pakku', 520)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dm_pakku', n); })

              Column() {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.checkmark_shield'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('智能权重屏蔽等级（视频）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuMinWeight <= 0 ? '关闭' : ('等级 ' + this.cfg.danmakuMinWeight))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.danmakuMinWeight, min: 0, max: 10, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuMinWeight = Math.round(v); });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 8 })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.square_stack_3d'),
                  title: '合并重复弹幕（Pakku）',
                  subtitle: '自动合并相似刷屏弹幕并标注 ×N 计数',
                  isOn: this.cfg.danmakuMergeDup,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuMergeDup = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.enlarge_window'),
                  title: '合并后动态放大字号',
                  subtitle: '重复条数达到阈值时自动按比例增大弹幕字号',
                  isOn: this.cfg.danmakuMergeScaleOn,
                  disabled: !this.cfg.danmakuMergeDup,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuMergeScaleOn = v; }); }
                })
                if (this.cfg.danmakuMergeDup && this.cfg.danmakuMergeScaleOn) {
                  SettingsDivider()
                  Column({ space: 6 }) {
                    Row({ space: 8 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.slider_horizontal_2'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                        glyphSize: 20,
                        slotSize: 22
                      })
                      Text('放大起效阈值').fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
                      Blank()
                      Text(this.cfg.danmakuMergeThreshold + ' 条起').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%').alignItems(VerticalAlign.Center)
                    Slider({ value: this.cfg.danmakuMergeThreshold, min: 2, max: 8, step: 1 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.danmakuMergeThreshold = Math.round(v); });
                      })

                    Row({ space: 8 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.textformat_size_square'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                        glyphSize: 20,
                        slotSize: 22
                      })
                      Text('字号增长率').fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
                      Blank()
                      Text('+' + Math.round(this.cfg.danmakuMergeRate * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%').alignItems(VerticalAlign.Center)
                    Slider({ value: Math.round(this.cfg.danmakuMergeRate * 100), min: 5, max: 35, step: 5 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.danmakuMergeRate = v / 100; });
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.paintpalette'),
                  title: '显示会员彩色弹幕',
                  subtitle: '关闭后过滤所有非白色彩色弹幕',
                  isOn: !this.cfg.danmakuBlockColor,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockColor = !v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.ellipsis_message_slash'),
                  title: '屏蔽滚动弹幕',
                  isOn: this.cfg.danmakuBlockScroll,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockScroll = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_top'),
                  title: '屏蔽顶部弹幕',
                  isOn: this.cfg.danmakuBlockTop,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockTop = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_bottom'),
                  title: '屏蔽底部弹幕',
                  isOn: this.cfg.danmakuBlockBottom,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockBottom = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '弹幕屏蔽词 / 正则与 JSON 导入导出',
                  valueText: this.cfg.danmakuBlockedWords.length > 0 ? (this.cfg.danmakuBlockedWords.length + ' 条') : '',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                  onTap: () => { this.openSheet('blockWords'); }
                })
                if (this.cfg.danmakuBlockedHashes.length > 0) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.trash'),
                    title: '清空已点选屏蔽的弹幕发送者',
                    valueText: this.cfg.danmakuBlockedHashes.length + ' 人',
                    danger: true,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dm_pakku', 560),
                    onTap: () => {
                      Haptics.soft();
                      this.save((c: AppSettings) => { c.danmakuBlockedHashes = []; });
                      Toast.ok('已清空弹幕发送者屏蔽列表');
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dm_pakku', this.winWidthVp, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dm_pakku', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_dm_pakku')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_dm_pakku', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_dm_pakku', n);
                this.recordAnchor('dm_pakku', n);
              })
            }

            SettingsGroupTitle({
              label: this.simpleSettingsMode ? 'AI / CC 字幕' : 'AI / CC 字幕与自定义样式',
              entered: this.entered,
              distanceVp: this.cardDist('g_subtitle', 680)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_subtitle', n); })

            Column() {
              // 实时字幕预览画布 + 一键风格预设 + 重置
              Column({ space: 10 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.AI_subtitles'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_subtitle', 720),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('字幕实时预览与风格预设')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                SubtitlePreviewCard({
                  fontSize: this.cfg.subtitleFontSize,
                  secondaryFontSize: this.cfg.secondarySubFontSize,
                  secondaryOpacity: this.cfg.secondarySubOpacity,
                  spacing: this.cfg.subtitleSpacing,
                  bottomOffsetFs: this.cfg.subtitleBottomOffsetFs,
                  horizontalAlign: this.cfg.subtitleHorizontalAlign,
                  maxWidthPct: this.cfg.subtitleMaxWidthPct,
                  fontWeightMode: this.cfg.subtitleFontWeight,
                  textColor: this.cfg.subtitleTextColor,
                  strokeStyle: this.cfg.subtitleStrokeStyle,
                  bgOpacity: this.cfg.subtitleBgOpacity,
                  bgColor: this.cfg.subtitleBgColor,
                  bgRadius: this.cfg.subtitleBgRadius,
                  overallOpacity: this.cfg.subtitleOpacity,
                  showSecondary: !this.simpleSettingsMode,
                  cardHeight: this.simpleSettingsMode ? 104 : 122
                })

                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(SUBTITLE_PRESETS, (ps: SubtitlePresetChoice) => {
                    Text(ps.label)
                      .fontSize(12)
                      .fontWeight(detectSubtitlePreset(this.cfg) === ps.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(detectSubtitlePreset(this.cfg) === ps.id ? Tokens.accentInk : Tokens.fg)
                      .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                      .margin({ right: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(detectSubtitlePreset(this.cfg) === ps.id ? Tokens.accent : Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        Haptics.tick();
                        this.save((c: AppSettings) => { applySubtitlePresetTo(c, ps.id); });
                        Toast.info('已应用「' + ps.label + '」字幕预设');
                      })
                  }, (ps: SubtitlePresetChoice) => 'sd_sp_' + ps.id + '_' + (detectSubtitlePreset(this.cfg) === ps.id ? '1' : '0'))

                  Text('重置')
                    .fontSize(12)
                    .fontColor(Tokens.dim)
                    .padding({ left: 11, right: 11, top: 6.5, bottom: 6.5 })
                    .margin({ bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.soft();
                      this.save((c: AppSettings) => { resetSubtitleStyleDefaultsTo(c); });
                      Toast.info('已恢复字幕默认位置与样式');
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 12, bottom: 8 })

              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.AI_subtitles'),
                title: '默认开启 CC / AI 字幕',
                subtitle: '视频包含字幕轨时自动挂载渲染；在播放页开关字幕会自动记忆此状态',
                isOn: this.cfg.subtitleOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_subtitle', 720),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.subtitleOn = v; }); }
              })
              .id('settings_danmaku_subtitle_on')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                title: 'Story 竖屏连刷开启 CC 字幕',
                subtitle: '在 Story 连刷页自动挂载官方 CC / AI 字幕，顶栏与面板开关字幕均自动记忆此状态',
                isOn: this.cfg.storySubtitleOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_subtitle', 720),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storySubtitleOn = v; }); }
              })
              .id('settings_danmaku_story_subtitle_on')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.AI_text_tv'),
                title: '播放控件显示 AI 字幕按钮',
                subtitle: '与「播放设置」双向同步，默认在竖屏半屏与全屏直接展示 AI 字幕控件按钮',
                valueText: subtitleCtrlBtnModeShortLabel(this.cfg.playerSubtitleBtnMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_subtitle', 720),
                onTap: () => { this.openSheet('subBtnMode'); }
              })
              .id('settings_danmaku_subtitle_btn_mode')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_tap'),
                title: 'AI 字幕按钮点击方式',
                subtitle: '与「播放设置」双向同步，默认单击一键开关字幕、长按选轨与样式',
                valueText: subtitleCtrlBtnTapModeShortLabel(this.cfg.playerSubtitleBtnTapMode),
                showArrow: false,
                disabled: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_subtitle', 720),
                onTap: () => { this.openSheet('subBtnTapMode'); }
              })
              .id('settings_danmaku_subtitle_btn_tap')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.Language_arrow_2_circlepath'),
                  title: '自动字幕选择偏好',
                  valueText: optLabelOf(SUB_PREF_OPTS, this.cfg.subtitlePref),
                  showArrow: false,
                  disabled: !this.cfg.subtitleOn && !this.cfg.storySubtitleOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_subtitle', 720),
                  onTap: () => { this.openSheet('subPref'); }
                })
              }
              SettingsDivider()
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.align_bottom'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_subtitle', 720),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('横屏 / 全屏字幕距底位置（越大越靠上）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(this.cfg.subtitleBottomOffsetFs + '%').fontSize(Tokens.fsCaption).fontWeight(FontWeight.Bold).fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: this.cfg.subtitleBottomOffsetFs, min: 2, max: 45, step: 1 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.subtitleBottomOffsetFs = Math.round(v); });
                  })

                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(SUBTITLE_FS_POS_QUICKS, (q: SubtitlePosQuickChoice) => {
                    Text(q.label)
                      .fontSize(11)
                      .fontWeight(this.cfg.subtitleBottomOffsetFs === q.pct ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.cfg.subtitleBottomOffsetFs === q.pct ? Tokens.accentInk : Tokens.fg)
                      .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                      .margin({ right: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.cfg.subtitleBottomOffsetFs === q.pct ? Tokens.accent : Tokens.surface2)
                      .onClick(() => {
                        Haptics.tick();
                        this.save((c: AppSettings) => { c.subtitleBottomOffsetFs = q.pct; });
                      })
                  }, (q: SubtitlePosQuickChoice) => 'sd_pq_' + q.pct + '_' + (this.cfg.subtitleBottomOffsetFs === q.pct ? '1' : '0'))
                }.width('100%')

                if (!this.simpleSettingsMode) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.adapt_window_height'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('竖屏 / 半屏 / Story 字幕距底位置').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.subtitleBottomOffset + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.subtitleBottomOffset, min: 2, max: 35, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleBottomOffset = Math.round(v); });
                    })
                }

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.textformat_size_square'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_subtitle', 720),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('主字幕字号（全屏自动 +3vp）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(this.cfg.subtitleFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: this.cfg.subtitleFontSize, min: 11, max: 30, step: 1 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.subtitleFontSize = Math.round(v); });
                  })

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.circle_lefthalf_inset_filled'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_subtitle', 720),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('底框背景透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  Blank()
                  Text(this.cfg.subtitleBgOpacity <= 0.01 ? '无底框' : (Math.round(this.cfg.subtitleBgOpacity * 100) + '%'))
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }.width('100%').alignItems(VerticalAlign.Center)
                Slider({ value: Math.round(this.cfg.subtitleBgOpacity * 100), min: 0, max: 95, step: 5 })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.subtitleBgOpacity = Math.round(v) / 100; });
                  })

                if (!this.simpleSettingsMode) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.bold'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('字体粗细').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Row({ space: 8 }) {
                    ForEach(SUBTITLE_WEIGHT_CHOICES, (opt: SubtitleChoice) => {
                      Text(opt.label)
                        .fontSize(12)
                        .fontWeight(this.cfg.subtitleFontWeight === opt.id ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.cfg.subtitleFontWeight === opt.id ? Tokens.accentInk : Tokens.fg)
                        .layoutWeight(1)
                        .textAlign(TextAlign.Center)
                        .padding({ top: 6.5, bottom: 6.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.cfg.subtitleFontWeight === opt.id ? Tokens.accent : Tokens.surface2)
                        .onClick(() => {
                          Haptics.tick();
                          this.save((c: AppSettings) => { c.subtitleFontWeight = opt.id; });
                        })
                    }, (opt: SubtitleChoice) => 'sd_sw_' + opt.id + '_' + (this.cfg.subtitleFontWeight === opt.id ? '1' : '0'))
                  }.width('100%')

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.paintpalette'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('主字幕颜色').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Row({ space: 8 }) {
                      ForEach(SUBTITLE_TEXT_COLORS, (clr: SubtitleColorChoice) => {
                        Stack({ alignContent: Alignment.Center }) {
                          Row()
                            .width(22)
                            .height(22)
                            .borderRadius(11)
                            .backgroundColor(clr.hex)
                            .border({
                              width: this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? 2.2 : 0.8,
                              color: this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? Tokens.accent : Tokens.line
                            })
                        }
                        .width(26)
                        .height(26)
                        .onClick(() => {
                          Haptics.tick();
                          this.save((c: AppSettings) => { c.subtitleTextColor = clr.hex; });
                        })
                      }, (clr: SubtitleColorChoice) => 'sd_stc_' + clr.hex + '_' + (this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? '1' : '0'))
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.shadow'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('描边与投影').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Row({ space: 8 }) {
                    ForEach(SUBTITLE_STROKE_CHOICES, (opt: SubtitleChoice) => {
                      Text(opt.label)
                        .fontSize(12)
                        .fontWeight(this.cfg.subtitleStrokeStyle === opt.id ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.cfg.subtitleStrokeStyle === opt.id ? Tokens.accentInk : Tokens.fg)
                        .layoutWeight(1)
                        .textAlign(TextAlign.Center)
                        .padding({ top: 6.5, bottom: 6.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.cfg.subtitleStrokeStyle === opt.id ? Tokens.accent : Tokens.surface2)
                        .onClick(() => {
                          Haptics.tick();
                          this.save((c: AppSettings) => { c.subtitleStrokeStyle = opt.id; });
                        })
                    }, (opt: SubtitleChoice) => 'sd_sst_' + opt.id + '_' + (this.cfg.subtitleStrokeStyle === opt.id ? '1' : '0'))
                  }.width('100%')

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.text_aligncenter'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('水平对齐').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Row({ space: 8 }) {
                    ForEach(SUBTITLE_ALIGN_CHOICES, (opt: SubtitleChoice) => {
                      Text(opt.label)
                        .fontSize(12)
                        .fontWeight(this.cfg.subtitleHorizontalAlign === opt.id ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.cfg.subtitleHorizontalAlign === opt.id ? Tokens.accentInk : Tokens.fg)
                        .layoutWeight(1)
                        .textAlign(TextAlign.Center)
                        .padding({ top: 6.5, bottom: 6.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.cfg.subtitleHorizontalAlign === opt.id ? Tokens.accent : Tokens.surface2)
                        .onClick(() => {
                          Haptics.tick();
                          this.save((c: AppSettings) => { c.subtitleHorizontalAlign = opt.id; });
                        })
                    }, (opt: SubtitleChoice) => 'sd_sal_' + opt.id + '_' + (this.cfg.subtitleHorizontalAlign === opt.id ? '1' : '0'))
                  }.width('100%')

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.adapt_window_width'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('字幕最大行宽').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.subtitleMaxWidthPct + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.subtitleMaxWidthPct, min: 50, max: 96, step: 2 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleMaxWidthPct = Math.round(v); });
                    })

                  if (this.cfg.subtitleBgOpacity > 0.01) {
                    Row({ space: 8 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.paintbrush'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_subtitle', 720),
                        glyphSize: 20,
                        slotSize: 22
                      })
                      Text('底框色调').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    }.width('100%').alignItems(VerticalAlign.Center)
                    Flex({ wrap: FlexWrap.Wrap }) {
                      ForEach(SUBTITLE_BG_COLORS, (clr: SubtitleColorChoice) => {
                        Row({ space: 5 }) {
                          Row()
                            .width(13)
                            .height(13)
                            .borderRadius(6.5)
                            .backgroundColor(clr.hex)
                            .border({ width: 0.8, color: '#66FFFFFF' })
                          Text(clr.name)
                            .fontSize(11.5)
                            .fontWeight(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? FontWeight.Bold : FontWeight.Normal)
                            .fontColor(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? Tokens.accent : Tokens.fg)
                        }
                        .padding({ left: 9, right: 10, top: 5.5, bottom: 5.5 })
                        .margin({ right: 8, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? Tokens.accentSoft : Tokens.surface2)
                        .onClick(() => {
                          Haptics.tick();
                          this.save((c: AppSettings) => { c.subtitleBgColor = clr.hex; });
                        })
                      }, (clr: SubtitleColorChoice) => 'sd_sbc_' + clr.hex + '_' + (this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? '1' : '0'))
                    }.width('100%')

                    Row({ space: 8 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.play_round_rectangle'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_subtitle', 720),
                        glyphSize: 20,
                        slotSize: 22
                      })
                      Text('底框圆角').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                      Blank()
                      Text(this.cfg.subtitleBgRadius + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%').alignItems(VerticalAlign.Center)
                    Slider({ value: this.cfg.subtitleBgRadius, min: 0, max: 18, step: 1 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.subtitleBgRadius = Math.round(v); });
                      })
                  }

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.drop_halffull'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('整体字幕不透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(Math.round(this.cfg.subtitleOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: Math.round(this.cfg.subtitleOpacity * 100), min: 40, max: 100, step: 5 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleOpacity = Math.round(v) / 100; });
                    })

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.AI_translate'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('副字幕字号（双语）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.secondarySubFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.secondarySubFontSize, min: 10, max: 24, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.secondarySubFontSize = Math.round(v); });
                    })

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.circle_lefthalf_inset_filled'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('副字幕不透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(Math.round(this.cfg.secondarySubOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: Math.round(this.cfg.secondarySubOpacity * 100), min: 30, max: 100, step: 5 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.secondarySubOpacity = v / 100; });
                    })

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.line_text_alignmiddle'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_subtitle', 720),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('双语字幕行距').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.subtitleSpacing + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Slider({ value: this.cfg.subtitleSpacing, min: 0, max: 16, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleSpacing = Math.round(v); });
                    })
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.mic'),
                title: '语音转写 API（字幕兜底）',
                subtitle: '官方字幕缺失或识别出错时，手动调用自配接口转写生成画面字幕',
                valueText: this.cfg.asrEnabled
                  ? (AiClientApi.hasAsrConfig(this.cfg) ? '已开启' : '待补全配置')
                  : '未开启',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_subtitle', 720),
                onTap: () => {
                  this.stack.pushPathByName('settings_ai', makeSettingsAnchorParam('asr_section'));
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'subtitle', this.winWidthVp, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_subtitle', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_subtitle')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_subtitle', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_subtitle', n);
              this.recordAnchor('subtitle', n);
            })

            if (this.simpleSettingsMode) {
              SettingsSimpleModeExpandBar({
                hintText: '当前处于简洁模式，已隐藏直播弹幕、Pakku 与双语字幕进阶项',
                playerInfoBoxStyle: this.playerInfoBoxStyle,
                winWidthVp: this.winWidthVp,
                pal: currentThemePalette(),
                onSwitchFullMode: () => {
                  this.simpleSettingsMode = false;
                  this.save((c: AppSettings) => {
                    c.simpleSettingsMode = false;
                  });
                  Toast.ok('已切换至完整模式，展开全部弹幕与字幕设置');
                }
              })
                .id('danmaku_expand_full_mode_bar')
            }

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.dmSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.sheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
