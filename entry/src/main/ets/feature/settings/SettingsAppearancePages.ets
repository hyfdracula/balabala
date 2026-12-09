import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import {
  AppIconCatalog,
  CURATED_ICON_PRESETS,
  ICON_BGS,
  ICON_STYLES,
  IconBgSpec,
  IconPresetSpec,
  IconStyleSpec,
  ParsedIconCombo
} from '../../common/AppIconCatalog';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  FONT_SCALE_DEFAULT,
  FONT_SCALE_MAX,
  FONT_SCALE_MIN,
  FONT_SCALE_PRESETS,
  FONT_SCALE_SYSTEM,
  ScalePreset,
  UI_SCALE_MAX,
  UI_SCALE_MIN,
  UI_SCALE_PRESETS,
  UI_SCALE_SYSTEM,
  fontScaleSummary,
  normalizeFontScale,
  normalizeUiScale,
  uiScaleSummary
} from '../../common/DisplayScale';
import { Haptics } from '../../common/Haptics';
import {
  DOCK_GLASS_INVERT_THRESHOLD,
  DOCK_GLASS_PRESETS,
  DOCK_GLASS_STRENGTH_DEFAULT,
  DOCK_GLASS_STRENGTH_MAX,
  DOCK_GLASS_STRENGTH_MIN,
  DockGlassPreset,
  Mat,
  dockGlassStrengthSummary,
  dockGlassStrengthTierLabel,
  normalizeDockGlassStrength
} from '../../common/Mat';
import {
  BloomWaveTracker,
  ENTER_ANIM_GLOW,
  ENTER_ANIM_OFF,
  Motion,
  MOTION_CLASSIC,
  MOTION_VIVID
} from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { THEME_AUTO, THEME_DARK, THEME_LIGHT, applyAccentColor, applyPureBlackDark } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { ACCENT_PRESETS, AccentPreset, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  AnchorPopupOptions,
  OptionSheetContent,
  PickOption,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow
} from './SettingsWidgets';

const THEME_OPTIONS: PickOption[] = [
  { id: THEME_AUTO, label: '跟随系统', desc: '自动随鸿蒙系统深浅模式切换' },
  { id: THEME_LIGHT, label: '浅色', desc: '明亮干净的日间视觉' },
  { id: THEME_DARK, label: '深色', desc: '深邃低眩光夜间护眼视觉' }
];

const MOTION_OPTIONS: PickOption[] = [
  { id: MOTION_VIVID, label: '灵动', desc: '空间瀑布绽放、180° 图标旋正、顶栏横扫与光效（默认）' },
  { id: MOTION_CLASSIC, label: '经典', desc: '保留统一弹簧、数字翻滚、一镜到底与触感，更简洁克制' }
];

const SKIN_OPTIONS: PickOption[] = [
  { id: 'glass', label: '沉浸光感', desc: '液态玻璃实时模糊与高光描边，通透轻盈' },
  { id: 'solid', label: '经典实色', desc: '零模糊纯实色卡片与清晰边框，极致省电高帧' }
];

const PLAYER_CTRL_STYLE_OPTIONS: PickOption[] = [
  { id: 'dark_blur', label: '原始黑色模糊', desc: '默认推荐：低功耗暗色半透控制按钮，省电稳帧' },
  { id: 'glass', label: '沉浸光感按钮', desc: '播放页与竖屏连刷画面按钮升级为实时折射光感，增加额外渲染功耗' }
];

export function countPowerVisualSwitches(cfg: AppSettings): number {
  let n: number = 0;
  if (cfg.topBarGlassMask) {
    n += 1;
  }
  if (cfg.searchResultImmersive) {
    n += 1;
  }
  if (cfg.playerControlsImmersive) {
    n += 1;
  }
  if (cfg.playerPanelImmersive) {
    n += 1;
  }
  return n;
}

export function summarizeAdvancedVisual(cfg: AppSettings, hdsOn: boolean): string {
  const extra: number = countPowerVisualSwitches(cfg);
  if (!hdsOn || cfg.materialQuality === 'smooth') {
    return extra > 0 ? ('实色省电 · 进阶' + extra + '项') : '经典实色 · 省电';
  }
  const tier: string = cfg.materialQuality === 'soft' ? '轻柔' : '精美';
  return extra > 0 ? (tier + ' · 已开' + extra + '项') : ('光感 · ' + tier);
}

const LAYOUT_OPTIONS: PickOption[] = [
  { id: 'list', label: '长条', desc: '单列横向卡片，标题与播放量一目了然' },
  { id: 'grid2', label: '双列卡', desc: '经典双列瀑布流，一屏信息均衡' },
  { id: 'grid3', label: '三列卡', desc: '高密度三列浏览，快速扫图' },
  { id: 'large', label: '大封面', desc: '16:9 宽幅大封面沉浸卡片' }
];

const DYN_LAYOUT_OPTIONS: PickOption[] = [
  { id: '', label: '自动', desc: '平板/大屏默认多列瀑布流，手机默认大卡片' },
  { id: 'list', label: '长条', desc: '紧凑横向条卡片，平板自动扩展为 2~3 列' },
  { id: 'grid2', label: '双列卡', desc: '均衡瀑布流卡片，平板自动扩展为 3~5 列' },
  { id: 'grid3', label: '三列卡', desc: '高密度多列紧凑视图，平板自动扩展为 4~5 列' },
  { id: 'large', label: '大卡片', desc: '经典完整动态卡片（大屏居中限宽阅读）' }
];

const ANIM_OPTIONS: PickOption[] = [
  { id: 'scale', label: '缩放展开', desc: '由小到大弹性绽放入场，动感鲜明（默认）' },
  { id: 'glow', label: '微亮落位', desc: '斜向柔光扫过提亮并轻缓落位，通透细腻' },
  { id: 'float', label: '上浮', desc: '自下而上大幅顺滑上浮入场，层次清晰' },
  { id: 'off', label: '关闭', desc: '关闭条目入场动效，卡片直接呈现' }
];
const ANIM_PREVIEW_IDX: number[] = [0, 1];

const MATERIAL_OPTIONS: PickOption[] = [
  { id: 'exquisite', label: '精美', desc: '高饱和原生 HDS 沉浸液态玻璃与光感描边' },
  { id: 'soft', label: '轻柔', desc: '柔和低饱和磨砂质感，柔和通透' },
  { id: 'smooth', label: '流畅', desc: '关闭实时 GPU 模糊，切换至经典实色皮肤' }
];

const TOP_BAR_WIDTH_OPTIONS: PickOption[] = [
  { id: 'fill', label: '铺满', desc: '延伸至右侧按钮，频道标签均匀分布' },
  { id: 'standard', label: '标准', desc: '默认舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊，释放更多顶栏留白（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致轻巧窄幅顶栏，保留更多画面（182vp）' }
];

const DOCK_WIDTH_OPTIONS: PickOption[] = [
  { id: 'auto', label: '自适应', desc: '根据屏幕宽度自动匹配最佳比例' },
  { id: 'standard', label: '标准', desc: '宽裕舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致极简底栏，释放更多画面（182vp）' }
];

const DOCK_LAYOUT_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中', desc: '导航胶囊与右侧功能圆钮整体居中紧邻（默认）' },
  { id: 'split', label: '分开', desc: '导航胶囊靠左、快捷按钮靠右两端分布' }
];

const START_TAB_OPTIONS: PickOption[] = [
  { id: '0', label: '首页（默认）', desc: '启动应用直接进入首页推荐流' },
  { id: '1', label: '动态', desc: '启动应用直接进入关注动态流' },
  { id: '3', label: '听', desc: '启动应用直接进入独立音频与歌单空间' },
  { id: '2', label: '我的', desc: '启动应用直接进入个人中心与稍后再看' }
];

const HOME_TAB_OPTIONS: PickOption[] = [
  { id: 'rcmd', label: '推荐（默认）' },
  { id: 'hot', label: '热门' },
  { id: 'bangumi', label: '番剧' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

const UP_TAB_OPTIONS: PickOption[] = [
  { id: 'videos', label: '投稿视频（默认）' },
  { id: 'dynamics', label: '动态' }
];

const HOME_SWIPE_OPTIONS: PickOption[] = [
  { id: 'off', label: '关闭横滑切频道', desc: '彻底杜绝首页滑动误切，仅通过顶部标签点击平滑切换' },
  { id: 'normal', label: '标准灵敏度', desc: '横向滑动即可跟手滑移并平滑切换频道' },
  { id: 'anti', label: '防误触（默认）', desc: '需明显横向手势主导才触发跟手滑移，竖滑刷流防误触' },
  { id: 'strong', label: '强防误触', desc: '需严格水平方向手势才触发跟手滑移，单手刷流零误触' }
];

/**
 * 外观设置二级页：
 * - 主题、8色主题色、交互动效双档（灵动/经典，锚点玻璃下拉实时零重启切换）、
 *   双皮肤（沉浸光感/经典实色）与三档材质、条目展示与入场动效、底栏配置、三级线性马达震动反馈；
 * - 全页采用真实空间距离瀑布绽放（中心轴等比生长，零纵向抖动）与二段 180° 旋正纯色图标。
 */
@Component
export struct SettingsAppearancePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink('sysFontScale') sysFontScale: number = 1.0;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink('effectiveUiScale') effectiveUiScale: number = 1.0;
  @StorageLink('uiScaleClamped') uiScaleClamped: boolean = false;
  @StorageLink('uiScaleSupported') uiScaleSupported: boolean = true;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'theme' | 'accent' | 'fontScale' | 'uiScale' | 'layout' | 'dynLayout' | 'anim' | 'topBarW' | 'dockW' | 'dockL' | 'startTab' | 'homeTab' | 'homeSwipe' | 'upTab'
  @State private sheetOpen: boolean = false;
  @State private fontSliderPct: number = 100;
  @State private fontSliding: boolean = false;
  @State private uiSliderPct: number = 100;
  @State private uiSliding: boolean = false;
  @State private entered: boolean = true;
  @State private animPreviewEntered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private animPreviewTimer: number = -1;

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.wave.reset();
      this.entered = false;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        this.entered = true;
      }, 36);
    } else {
      this.entered = true;
    }
  }

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.animPreviewTimer >= 0) {
      clearTimeout(this.animPreviewTimer);
      this.animPreviewTimer = -1;
    }
  }

  private replayAnimPreview(): void {
    if (this.animPreviewTimer >= 0) {
      clearTimeout(this.animPreviewTimer);
      this.animPreviewTimer = -1;
    }
    if (!Motion.isItemEnterAnimEnabled(this.cfg.itemEnterAnim)) {
      this.animPreviewEntered = true;
      return;
    }
    this.animPreviewEntered = false;
    this.animPreviewTimer = setTimeout(() => {
      this.animPreviewTimer = -1;
      this.animPreviewEntered = true;
    }, 100);
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    if (kind === 'fontScale') {
      const base: number = this.cfg.fontScale === FONT_SCALE_SYSTEM ? this.sysFontScale : this.cfg.fontScale;
      this.fontSliderPct = Math.max(80, Math.min(150, Math.round(base * 100)));
      this.fontSliding = false;
    } else if (kind === 'uiScale') {
      const base: number = this.cfg.uiScale === UI_SCALE_SYSTEM ? this.effectiveUiScale : this.cfg.uiScale;
      this.uiSliderPct = Math.max(75, Math.min(125, Math.round(base * 100)));
      this.uiSliding = false;
    }
    this.activeSheet = kind;
    this.sheetOpen = true;
    if (kind === 'anim') {
      this.replayAnimPreview();
    }
  }

  private commitFontScale(nextScale: number, showTip: boolean = false): void {
    const normalized: number = normalizeFontScale(nextScale);
    this.fontSliding = false;
    const displayBase: number = normalized === FONT_SCALE_SYSTEM ? this.sysFontScale : normalized;
    this.fontSliderPct = Math.max(80, Math.min(150, Math.round(displayBase * 100)));
    this.save((c: AppSettings) => {
      c.fontScale = normalized;
    });
    if (showTip) {
      Toast.ok('字体大小已设为「' + fontScaleSummary(normalized) + '」');
    }
  }

  private commitUiScale(nextScale: number, showTip: boolean = false): void {
    const normalized: number = normalizeUiScale(nextScale);
    this.uiSliding = false;
    const displayBase: number = normalized === UI_SCALE_SYSTEM ? 1.0 : normalized;
    this.uiSliderPct = Math.max(75, Math.min(125, Math.round(displayBase * 100)));
    this.save((c: AppSettings) => {
      c.uiScale = normalized;
    });
    if (showTip) {
      Toast.ok('界面缩放已设为「' + uiScaleSummary(normalized) + '」');
    }
  }

  private fontPreviewMultiplier(): number {
    if (!this.fontSliding) {
      return 1.0;
    }
    const curEff: number = this.effectiveFontScale > 0.4 ? this.effectiveFontScale : 1.0;
    return (this.fontSliderPct / 100) / curEff;
  }

  private fontBadgeText(): string {
    if (this.fontSliding) {
      return this.fontSliderPct + '%';
    }
    if (this.cfg.fontScale === FONT_SCALE_SYSTEM) {
      return '跟随系统 · ' + Math.round(this.sysFontScale * 100) + '%';
    }
    return fontScaleSummary(this.cfg.fontScale);
  }

  private uiBadgeText(): string {
    if (this.uiSliding) {
      return this.uiSliderPct + '%';
    }
    if (this.cfg.uiScale === UI_SCALE_SYSTEM) {
      return '跟随系统 · ' + Math.round(this.effectiveUiScale * 100) + '%';
    }
    return uiScaleSummary(this.cfg.uiScale);
  }

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
  }

  private accentLabel(): string {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === this.cfg.accentId) {
        return ACCENT_PRESETS[i].name;
      }
    }
    return '珊瑚粉';
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'accent') {
      Column({ space: 14 }) {
        Text('主题色')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(ACCENT_PRESETS, (p: AccentPreset) => {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(p.light)
                if (this.cfg.accentId === p.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(18)
                    .fontColor(['#FFFFFF'])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .border({
                width: this.cfg.accentId === p.id ? 2.5 : 0,
                color: p.light
              })
              Text(p.name)
                .fontSize(11.5)
                .fontWeight(this.cfg.accentId === p.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.cfg.accentId === p.id ? Tokens.accent : Tokens.dim)
            }
            .width('24%')
            .margin({ bottom: 12 })
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              applyAccentColor(p.id);
              this.save((c: AppSettings) => { c.accentId = p.id; });
              this.sheetOpen = false;
            })
          }, (p: AccentPreset) => p.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'fontScale') {
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('字体大小')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxFontScale(1.15)
            Blank()
            if (this.cfg.fontScale !== FONT_SCALE_DEFAULT) {
              Text('恢复标准')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .margin({ right: 8 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitFontScale(FONT_SCALE_DEFAULT, true);
                })
            }
            Text(this.fontBadgeText())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 实时字号预览卡片（滑动期间零延迟实时缩放预览，松手或点选即全站秒生效）
          Column({ space: 6 }) {
            Text('实时字号预览')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxFontScale(1.1)
              .width('100%')
            Text('【4K】鸿蒙原生体验分享：更舒适清晰的追番与刷视频字号')
              .fontSize(Tokens.fsBody * this.fontPreviewMultiplier())
              .lineHeight(20 * this.fontPreviewMultiplier())
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text('BalaBala 频道 · 12.8万播放 · 刚刚')
              .fontSize(Tokens.fsCaption * this.fontPreviewMultiplier())
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text('评论预览：字号放大后，评论区长文、动态与专栏阅读都会同步变得更清晰省眼。')
              .fontSize(Tokens.fsFoot * this.fontPreviewMultiplier())
              .lineHeight(19 * this.fontPreviewMultiplier())
              .fontColor(Tokens.dim)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .border({ width: 0.5, color: Tokens.line })

          // 跟随系统字体开关
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随系统字体')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .maxFontScale(1.15)
              Text('开启后自动同步鸿蒙系统字体大小（当前系统 ' + Math.round(this.sysFontScale * 100) + '%）')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.cfg.fontScale === FONT_SCALE_SYSTEM })
              .selectedColor(Tokens.accent)
              .onChange((val: boolean) => {
                Haptics.toggle(val);
                if (val) {
                  this.commitFontScale(FONT_SCALE_SYSTEM, false);
                } else {
                  const fallback: number = Math.max(FONT_SCALE_MIN, Math.min(FONT_SCALE_MAX, this.sysFontScale));
                  this.commitFontScale(fallback, false);
                }
              })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)

          // 精细滑动调节条 + 步进按钮
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.max(80, this.fontSliderPct - 5);
                this.commitFontScale(nextPct / 100, false);
              })

              Slider({
                value: this.fontSliderPct,
                min: 80,
                max: 150,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .blockColor('#FFFFFF')
                .trackColor(Tokens.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(80, Math.min(150, Math.round(v / 5) * 5));
                  this.fontSliderPct = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.fontSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitFontScale(snapped / 100, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.min(150, this.fontSliderPct + 5);
                this.commitFontScale(nextPct / 100, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('80% 小')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('100% 标准')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('150% 特大')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
            }
            .width('100%')
            .padding({ left: 42, right: 42 })
          }
          .width('100%')

          // 快捷档位胶囊
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(FONT_SCALE_PRESETS, (p: ScalePreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005
                  ? FontWeight.Bold
                  : FontWeight.Medium)
                .fontColor(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005
                  ? Tokens.accentInk
                  : Tokens.fg)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005
                  ? Tokens.accent
                  : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitFontScale(p.scale, false);
                })
            }, (p: ScalePreset) => 'fs_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 560 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'uiScale') {
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('界面缩放')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxFontScale(1.15)
            Blank()
            if (this.cfg.uiScale !== UI_SCALE_SYSTEM) {
              Text('恢复跟随系统')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .margin({ right: 8 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitUiScale(UI_SCALE_SYSTEM, true);
                })
            }
            Text(this.uiBadgeText())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 当前窗口显示密度状态卡
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.aspectratio'))
                .fontSize(16)
                .maxFontScale(1.15)
                .fontColor([Tokens.accent])
              Text('当前逻辑视口宽度 ' + this.winWidthVp + ' vp · 生效比例 ' + Math.round(this.effectiveUiScale * 100) + '%')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .maxFontScale(1.15)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('整体调节卡片、按钮、图标与文字的显示比例：缩小可一屏展示更多视频与评论，放大让页面更清晰易点，不影响视频播放画质。')
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(Tokens.dim)
              .maxFontScale(1.15)
              .width('100%')

            if (this.uiScaleClamped) {
              Text('提示：当前屏幕密度已达系统允许上限，已自动按最高可用缩放比例生效。')
                .fontSize(11)
                .lineHeight(16)
                .fontColor(Tokens.warn)
                .maxFontScale(1.15)
                .width('100%')
            }
            if (!this.uiScaleSupported) {
              Text('提示：当前设备形态或窗口模式暂不支持自定义窗口缩放，已保持系统默认比例。')
                .fontSize(11)
                .lineHeight(16)
                .fontColor(Tokens.warn)
                .maxFontScale(1.15)
                .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .border({ width: 0.5, color: Tokens.line })

          // 跟随系统显示大小开关
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随系统显示大小')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .maxFontScale(1.15)
              Text('关闭后可为 BalaBala 单独设定全局界面缩放比例')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.cfg.uiScale === UI_SCALE_SYSTEM })
              .selectedColor(Tokens.accent)
              .onChange((val: boolean) => {
                Haptics.toggle(val);
                if (val) {
                  this.commitUiScale(UI_SCALE_SYSTEM, false);
                } else {
                  const fallback: number = Math.max(UI_SCALE_MIN, Math.min(UI_SCALE_MAX, this.effectiveUiScale));
                  this.commitUiScale(fallback, false);
                }
              })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)

          // 精细滑动调节条 + 步进按钮
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.max(75, this.uiSliderPct - 5);
                this.commitUiScale(nextPct / 100, false);
              })

              Slider({
                value: this.uiSliderPct,
                min: 75,
                max: 125,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .blockColor('#FFFFFF')
                .trackColor(Tokens.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(75, Math.min(125, Math.round(v / 5) * 5));
                  this.uiSliderPct = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.uiSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitUiScale(snapped / 100, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.min(125, this.uiSliderPct + 5);
                this.commitUiScale(nextPct / 100, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('75% 极紧凑')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('100% 标准')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('125% 放大')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxFontScale(1.1)
            }
            .width('100%')
            .padding({ left: 42, right: 42 })
          }
          .width('100%')

          // 快捷档位胶囊
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(UI_SCALE_PRESETS, (p: ScalePreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005
                  ? FontWeight.Bold
                  : FontWeight.Medium)
                .fontColor(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005
                  ? Tokens.accentInk
                  : Tokens.fg)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005
                  ? Tokens.accent
                  : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitUiScale(p.scale, false);
                })
            }, (p: ScalePreset) => 'us_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 560 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'theme') {
      OptionSheetContent({
        title: '主题模式',
        options: THEME_OPTIONS,
        selectedId: this.cfg.themeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.themeMode = id; });
          AppStorage.setOrCreate('themeReq', id + '|' + Date.now());
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'layout') {
      OptionSheetContent({
        title: '条目展示',
        options: LAYOUT_OPTIONS,
        selectedId: this.cfg.homeLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeLayout = id; });
          this.sheetOpen = false;
          Toast.info('已切换为「' + this.optionLabel(LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'dynLayout') {
      OptionSheetContent({
        title: '动态条目展示',
        options: DYN_LAYOUT_OPTIONS,
        selectedId: this.cfg.dynLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dynLayout = id; });
          this.sheetOpen = false;
          Toast.info('动态布局已切换为「' + this.optionLabel(DYN_LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'anim') {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text('条目入场动效')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
          if (this.cfg.itemEnterAnim !== ENTER_ANIM_OFF) {
            Text('重播预览')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.replayAnimPreview();
              })
          }
          Text('完成')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.sheetOpen = false;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时双卡动效预览舞台（点选下方任意风格立即回放所见即所得，清晰对比三套差异）
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            ForEach(ANIM_PREVIEW_IDX, (idx: number) => {
              Stack({ alignContent: Alignment.Center }) {
                Column({ space: 6 }) {
                  Row()
                    .width('100%')
                    .height(58)
                    .borderRadius(Tokens.rSm)
                    .linearGradient({
                      angle: 135,
                      colors: idx === 0
                        ? [[Tokens.accentSoft, 0.0], [Tokens.surface2, 1.0]]
                        : [[Tokens.surface2, 0.0], [Tokens.accentSoft, 1.0]]
                    })
                  Column({ space: 4 }) {
                    Row()
                      .width('86%')
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(this.themeDark ? '#3DFFFFFF' : '#260F172A')
                    Row()
                      .width('56%')
                      .height(6)
                      .borderRadius(3)
                      .backgroundColor(this.themeDark ? '#24FFFFFF' : '#160F172A')
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: 2, right: 2 })
                }
                .width('100%')
                .height('100%')
                .padding(7)

                if (this.cfg.itemEnterAnim === ENTER_ANIM_GLOW) {
                  Row()
                    .width('72%')
                    .height('190%')
                    .rotate({ z: 1, angle: 18 })
                    .translate({ x: this.animPreviewEntered ? '160%' : '-125%' })
                    .animation(this.animPreviewEntered
                      ? Motion.itemEnterGlowSweepAnim(idx * 120, this.motionMode)
                      : null)
                    .linearGradient({
                      angle: 90,
                      colors: this.themeDark
                        ? [['#00FFFFFF', 0.0], ['#55FFFFFF', 0.24], ['#D9FFFFFF', 0.48], [Tokens.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                        : [['#00FFFFFF', 0.0], [Tokens.accentSoft, 0.20], ['#F0FFFFFF', 0.48], [Tokens.accentTintBorder, 0.74], ['#00FFFFFF', 1.0]]
                    })
                    .opacity(this.animPreviewEntered ? 0 : 0.96)
                    .animation(this.animPreviewEntered
                      ? Motion.itemEnterGlowFadeAnim(idx * 120, this.motionMode)
                      : null)
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .layoutWeight(1)
              .height(102)
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)
              .opacity(this.animPreviewEntered ? 1 : 0)
              .animation(this.animPreviewEntered
                ? Motion.itemEnterOpacityAnim(idx * 120, this.motionMode, this.cfg.itemEnterAnim)
                : null)
              .scale({
                x: this.animPreviewEntered ? 1 : Motion.itemEnterStartScale(this.cfg.itemEnterAnim),
                y: this.animPreviewEntered ? 1 : Motion.itemEnterStartScale(this.cfg.itemEnterAnim)
              })
              .translate({
                y: this.animPreviewEntered ? 0 : Motion.itemEnterStartLift(this.cfg.itemEnterAnim)
              })
              .animation(this.animPreviewEntered
                ? Motion.itemEnterTransformAnim(idx * 120, this.motionMode, this.cfg.itemEnterAnim)
                : null)
            }, (idx: number) => 'anim_prev_' + idx)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .clip(true)

          Text('生效场景：首页刷新/切换频道及播放页相关推荐卡片入场')
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .width('100%')
        }
        .width('100%')

        Column({ space: 8 }) {
          ForEach(ANIM_OPTIONS, (opt: PickOption) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.itemEnterAnim === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.itemEnterAnim === opt.id ? Tokens.accent : Tokens.fg)
                if (opt.desc !== undefined && opt.desc !== '') {
                  Text(opt.desc)
                    .fontSize(11.5)
                    .fontColor(Tokens.dim2)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.cfg.itemEnterAnim === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([Tokens.accent])
                  .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.itemEnterAnim === opt.id ? Tokens.accentSoft : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => { c.itemEnterAnim = opt.id; });
              AppStorage.setOrCreate('homeEnterAnimPreviewTick', Date.now());
              this.replayAnimPreview();
              Toast.info(opt.id === ENTER_ANIM_OFF ? '已关闭条目入场动效' : ('已切换为「' + opt.label + '」条目入场动效'));
            })
          }, (opt: PickOption) => opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'topBarW') {
      OptionSheetContent({
        title: '顶部导航栏宽度',
        options: TOP_BAR_WIDTH_OPTIONS,
        selectedId: this.cfg.topBarWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.topBarWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'dockW') {
      OptionSheetContent({
        title: '底部导航栏宽度',
        options: DOCK_WIDTH_OPTIONS,
        selectedId: this.cfg.dockWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'startTab') {
      OptionSheetContent({
        title: '默认启动页',
        options: START_TAB_OPTIONS,
        selectedId: String(this.cfg.defaultStartTab),
        onPick: (id: string) => {
          const idx: number = Number(id);
          this.save((c: AppSettings) => { c.defaultStartTab = Number.isFinite(idx) ? idx : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeTab') {
      OptionSheetContent({
        title: '首页默认频道',
        options: HOME_TAB_OPTIONS,
        selectedId: this.cfg.defaultHomeTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.defaultHomeTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'upTab') {
      OptionSheetContent({
        title: 'UP 主空间默认标签',
        options: UP_TAB_OPTIONS,
        selectedId: this.cfg.upSpaceDefaultTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.upSpaceDefaultTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeSwipe') {
      OptionSheetContent({
        title: '首页横滑切频道防误触阈值',
        options: HOME_SWIPE_OPTIONS,
        selectedId: this.cfg.homeSwipeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeSwipeMode = id; });
          this.sheetOpen = false;
        }
      })
    } else {
      OptionSheetContent({
        title: '页签与迷你栏布局',
        options: DOCK_LAYOUT_OPTIONS,
        selectedId: this.cfg.dockLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockLayout = id; });
          this.sheetOpen = false;
        }
      })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '外观设置',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll() {
          Column({ space: 9 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({
                label: '主题',
                entered: this.entered,
                distanceVp: this.cardDist('g_theme', 0)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_theme', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.moon'),
                  title: '主题',
                  valueText: this.optionLabel(THEME_OPTIONS, this.cfg.themeMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('theme'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.paintpalette'),
                  title: '主题色',
                  valueText: this.accentLabel(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('accent'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.paintbrush'),
                  title: '应用图标',
                  subtitle: '精选预设与 50 款样式配色自由定制',
                  valueText: AppIconCatalog.shortValueLabelOf(this.cfg.appIcon),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => {
                    this.stack.pushPathByName('settings_icon', null);
                  }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.moon_fill'),
                    title: '纯黑深色主题（AMOLED）',
                    subtitle: '深色模式下采用 #000000 纯黑背景，护眼且更省电',
                    isOn: this.cfg.pureBlackDark,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_theme', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.pureBlackDark = v; });
                      applyPureBlackDark(v);
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.eye_slash'),
                    title: '深色下封面压暗护眼',
                    subtitle: '深色模式下为明亮视频封面叠加柔和压暗滤镜（查看大图不受影响）',
                    isOn: this.cfg.darkCoverDim,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_theme', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.darkCoverDim = v; });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_theme', n); })

              SettingsGroupTitle({
                label: '显示与缩放',
                entered: this.entered,
                distanceVp: this.cardDist('g_scale', 110)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_scale', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.textformat_size_square'),
                  title: '字体大小',
                  subtitle: '独立调节全站文字字号，或跟随系统字体设置',
                  valueText: fontScaleSummary(this.cfg.fontScale),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_scale', 140),
                  onTap: () => { this.openSheet('fontScale'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '界面缩放',
                  subtitle: '整体调节卡片、图标与控件显示密度（不影响视频画质）',
                  valueText: uiScaleSummary(this.cfg.uiScale),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_scale', 140),
                  onTap: () => { this.openSheet('uiScale'); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_scale', 140), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_scale', 140), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_scale', n); })

              SettingsGroupTitle({
                label: '高级视觉与光感（功耗相关）',
                entered: this.entered,
                distanceVp: this.cardDist('g_motion', 140)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_motion', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.sun_max'),
                  title: '高级视觉与光感',
                  subtitle: '统一管理沉浸光感皮肤、材质档位、顶部羽化模糊、搜索与播放页光感及动效转场',
                  valueText: summarizeAdvancedVisual(this.cfg, this.hdsOn),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_motion', 180),
                  onTap: () => {
                    this.stack.pushPathByName('settings_advanced_visual', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_motion', n); })

              SettingsGroupTitle({
                label: '首页与卡片',
                entered: this.entered,
                distanceVp: this.cardDist('g_ui', 340)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_ui', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '条目展示',
                  subtitle: '长条 / 双列卡 / 三列卡 / 大封面',
                  valueText: this.optionLabel(LAYOUT_OPTIONS, this.cfg.homeLayout),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('layout'); }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.square_grid_2x2'),
                    title: '动态条目展示',
                    subtitle: '自动 / 长条 / 双列卡 / 三列卡 / 大卡片',
                    valueText: this.optionLabel(DYN_LAYOUT_OPTIONS, this.cfg.dynLayout),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ui', 380),
                    onTap: () => { this.openSheet('dynLayout'); }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_ui', n); })

              if (!this.simpleSettingsMode) {
                SettingsGroupTitle({
                  label: '顶栏与底栏',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_dock', 500)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_dock', n); })

                Column() {
                  SettingsLinkRow({
                    title: '顶部导航栏宽度',
                    subtitle: '铺满 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(TOP_BAR_WIDTH_OPTIONS, this.cfg.topBarWidth),
                    showArrow: false,
                    onTap: () => { this.openSheet('topBarW'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '底部导航栏宽度',
                    subtitle: '自适应 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(DOCK_WIDTH_OPTIONS, this.cfg.dockWidth),
                    showArrow: false,
                    onTap: () => { this.openSheet('dockW'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '页签与迷你栏布局',
                    subtitle: '居中 / 分开（默认居中）',
                    valueText: this.optionLabel(DOCK_LAYOUT_OPTIONS, this.cfg.dockLayout),
                    showArrow: false,
                    onTap: () => { this.openSheet('dockL'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '顶栏滚动隐藏',
                    subtitle: '首页与动态上滑隐藏顶部悬浮栏，下滑恢复',
                    isOn: this.cfg.topBarAutoHide,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.topBarAutoHide = v; });
                      if (!v) {
                        AppStorage.setOrCreate('topBarHidden', false);
                      }
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '底栏滚动隐藏',
                    subtitle: '上滑隐藏悬浮页签栏，下滑恢复',
                    isOn: this.cfg.dockAutoHide,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dockAutoHide = v; });
                      if (!v) {
                        AppStorage.setOrCreate('dockHidden', false);
                      }
                    }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '默认启动页',
                    subtitle: '冷启动应用时默认进入的底栏页签',
                    valueText: this.optionLabel(START_TAB_OPTIONS, String(this.cfg.defaultStartTab)),
                    showArrow: false,
                    onTap: () => { this.openSheet('startTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '首页默认频道',
                    subtitle: '进入首页时默认打开的内容频道',
                    valueText: this.optionLabel(HOME_TAB_OPTIONS, this.cfg.defaultHomeTab),
                    showArrow: false,
                    onTap: () => { this.openSheet('homeTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '首页横滑切频道',
                    subtitle: '调整灵敏度或关闭横滑切换',
                    valueText: this.optionLabel(HOME_SWIPE_OPTIONS, this.cfg.homeSwipeMode),
                    showArrow: false,
                    onTap: () => { this.openSheet('homeSwipe'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: 'UP 主空间默认标签',
                    subtitle: '打开 UP 主个人空间时优先展示投稿视频或动态',
                    valueText: this.optionLabel(UP_TAB_OPTIONS, this.cfg.upSpaceDefaultTab),
                    showArrow: false,
                    onTap: () => { this.openSheet('upTab'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '返回时直接退出',
                    subtitle: '关闭后在「动态 / 我的」按返回先切回「首页」，再按退出应用',
                    isOn: this.cfg.backExitDirect,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.backExitDirect = v; });
                    }
                  })
                }
                .width('100%')
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_dock', n); })
              }

              SettingsGroupTitle({
                label: '触感反馈',
                entered: this.entered,
                distanceVp: this.cardDist('g_hap', 700)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_hap', n); })

              Column() {
                SettingsToggleRow({
                  title: '震动反馈',
                  subtitle: '全站语义线性马达触感与页签轻触反馈',
                  isOn: this.cfg.haptics,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.haptics = v; });
                  }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '点赞震动反馈',
                    subtitle: '点赞成功时的触感确认，取消点赞不震',
                    isOn: this.cfg.likeHaptics,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.likeHaptics = v; });
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '三连长按震动',
                    subtitle: '长按点赞三连期间持续震动，松手即停',
                    isOn: this.cfg.tripleHoldHaptics,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.tripleHoldHaptics = v; });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_hap', n); })

              if (this.simpleSettingsMode) {
                Text('当前处于简洁模式，已隐藏进阶外观与顶栏/底栏自定义项；可在设置底部关闭「简洁模式」查看全部。')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: 6, right: 6, top: 2 })
              }

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点挂载 bindSheet，杜绝同节点冲突
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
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
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 高级视觉与光感（功耗相关）独立统一大类页：
 * - 将全站所有涉及实时光学折射、离屏羽化模糊与高帧共享转场的功耗敏感高级视觉选项收归同一大类，便于按需平衡观感与续航；
 * - 涵盖：皮肤与光感档位 / 顶部羽化模糊与搜索沉浸 / 播放画面控制按钮样式（原始黑色模糊 vs 光感按钮）与播放页信息区光感 / 交互动效与一镜到底。
 */
@Component
export struct SettingsAdvancedVisualPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'material' | 'dockGlass'
  @State private sheetOpen: boolean = false;
  @State private dockGlowSlider: number = DOCK_GLASS_STRENGTH_DEFAULT;
  @State private motionPopupOpen: boolean = false;
  @State private skinPopupOpen: boolean = false;
  @State private playerCtrlPopupOpen: boolean = false;
  @State private entered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.wave.reset();
      this.entered = false;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        this.entered = true;
      }, 36);
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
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

  private dockGlowActive(): boolean {
    return this.hdsOn && this.cfg.materialQuality !== 'smooth';
  }

  private openSheet(kind: string): void {
    if (kind === 'dockGlass') {
      this.dockGlowSlider = normalizeDockGlassStrength(this.cfg.dockGlassStrength);
    }
    this.activeSheet = kind;
    this.sheetOpen = true;
  }

  private commitDockGlassStrength(nextVal: number, showTip: boolean = false): void {
    const normalized: number = normalizeDockGlassStrength(nextVal);
    this.dockGlowSlider = normalized;
    Mat.invalidate();
    this.save((c: AppSettings) => {
      c.dockGlassStrength = normalized;
    });
    if (showTip) {
      Toast.ok('底部沉浸光感已设为「' + dockGlassStrengthSummary(normalized) + '」');
    }
  }

  private dockGlowDescOf(strength: number): string {
    const s: number = normalizeDockGlassStrength(strength);
    for (let i = 0; i < DOCK_GLASS_PRESETS.length; i++) {
      if (DOCK_GLASS_PRESETS[i].strength === s) {
        return DOCK_GLASS_PRESETS[i].desc;
      }
    }
    if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
      return '超薄通透液态玻璃，自动随下方深浅视频封面变深并智能反色';
    }
    return '增强半透明磨砂底衬并固定高对比前景色，优先保证图标文字清晰易读';
  }

  private dockPreviewCapsuleBg(strength: number): string {
    const s: number = normalizeDockGlassStrength(strength);
    if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
      const frac: number = (100 - s) / (100 - DOCK_GLASS_INVERT_THRESHOLD);
      const a: number = Math.round(0x28 + frac * (0x4D - 0x28));
      const h: string = a.toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + '0F172A';
    }
    const frac: number = (DOCK_GLASS_INVERT_THRESHOLD - s) / DOCK_GLASS_INVERT_THRESHOLD;
    const a: number = Math.round(0x75 + frac * (0xDE - 0x75));
    const h: string = a.toString(16).toUpperCase().padStart(2, '0');
    return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
  }

  private dockPreviewOrbBg(strength: number): string {
    const s: number = normalizeDockGlassStrength(strength);
    if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
      const frac: number = (100 - s) / (100 - DOCK_GLASS_INVERT_THRESHOLD);
      const a: number = Math.round(0x2E + frac * (0x54 - 0x2E));
      const h: string = a.toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + 'FFFFFF';
    }
    return this.dockPreviewCapsuleBg(s);
  }

  private dockPreviewBorderColor(strength: number): string {
    const s: number = normalizeDockGlassStrength(strength);
    if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
      return '#8CFFFFFF';
    }
    return this.themeDark ? '#40FFFFFF' : '#CCFFFFFF';
  }

  private dockPreviewTabFg(strength: number): string {
    if (normalizeDockGlassStrength(strength) >= DOCK_GLASS_INVERT_THRESHOLD) {
      return '#F8FAFC';
    }
    return this.themeDark ? '#DCE2EC' : '#262A33';
  }

  private dockPreviewOrbFg(strength: number): string {
    if (normalizeDockGlassStrength(strength) >= DOCK_GLASS_INVERT_THRESHOLD) {
      return '#18191C';
    }
    return this.themeDark ? '#F2F4F8' : '#18191C';
  }

  private applyPowerSavingVisuals(): void {
    Haptics.confirm();
    this.save((c: AppSettings) => {
      c.topBarGlassMask = false;
      c.topBarGlassMaskMigratedV2 = true;
      c.searchResultImmersive = false;
      c.playerControlsImmersive = false;
      c.playerPanelImmersive = false;
    });
    Toast.ok('已关闭全部可选高耗光感与羽化模糊项（保留基础皮肤）');
  }

  @Builder
  skinPopupBuilder() {
    AnchorPopupOptions({
      options: SKIN_OPTIONS,
      selectedId: this.hdsOn ? 'glass' : 'solid',
      onPick: (id: string) => {
        this.skinPopupOpen = false;
        Mat.invalidate();
        const isGlass: boolean = id === 'glass';
        this.save((c: AppSettings) => {
          c.hdsOn = isGlass;
          if (!isGlass) {
            c.materialQuality = 'smooth';
          } else if (c.materialQuality === 'smooth') {
            c.materialQuality = 'exquisite';
          }
        });
        Toast.ok(isGlass ? '已切换至「沉浸光感 · 液态玻璃」皮肤' : '已切换至「经典实色」省电皮肤');
      }
    })
  }

  @Builder
  playerCtrlPopupBuilder() {
    AnchorPopupOptions({
      options: PLAYER_CTRL_STYLE_OPTIONS,
      selectedId: this.cfg.playerControlsImmersive ? 'glass' : 'dark_blur',
      onPick: (id: string) => {
        this.playerCtrlPopupOpen = false;
        const enableGlass: boolean = id === 'glass';
        this.save((c: AppSettings) => {
          c.playerControlsImmersive = enableGlass;
        });
        if (enableGlass) {
          if (!this.hdsOn || this.cfg.materialQuality === 'smooth') {
            Toast.info('已设为「沉浸光感」按钮（需开启沉浸光感皮肤）');
          } else {
            Toast.info('已切换为「沉浸光感」播放按钮（增加额外功耗）');
          }
        } else {
          Toast.ok('已恢复「原始黑色模糊」播放按钮（默认省电）');
        }
      }
    })
  }

  @Builder
  motionPopupBuilder() {
    AnchorPopupOptions({
      options: MOTION_OPTIONS,
      selectedId: this.cfg.motionMode,
      onPick: (id: string) => {
        this.motionPopupOpen = false;
        const normalized: string = Motion.normalize(id);
        this.save((c: AppSettings) => {
          c.motionMode = normalized;
          c.reduceMotion = normalized === MOTION_CLASSIC;
        });
        Toast.ok(normalized === MOTION_VIVID ? '已切换至「灵动」交互动效' : '已切换至「经典」交互动效');
      }
    })
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'material') {
      OptionSheetContent({
        title: '沉浸光感材质',
        options: MATERIAL_OPTIONS,
        selectedId: this.cfg.materialQuality,
        onPick: (id: string) => {
          Mat.invalidate();
          this.save((c: AppSettings) => {
            c.materialQuality = id;
            c.hdsOn = id !== 'smooth';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'anim') {
      OptionSheetContent({
        title: '条目入场动效',
        options: ANIM_OPTIONS,
        selectedId: this.cfg.itemEnterAnim,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.itemEnterAnim = id; });
          AppStorage.setOrCreate('homeEnterAnimPreviewTick', Date.now());
          this.sheetOpen = false;
          Toast.info(id === ENTER_ANIM_OFF ? '已关闭条目入场动效' : ('已切换为「' + this.optionLabel(ANIM_OPTIONS, id) + '」条目入场动效'));
        }
      })
    } else {
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('底部沉浸光感强度')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxFontScale(1.15)
            Blank()
            if (this.dockGlowSlider !== DOCK_GLASS_STRENGTH_DEFAULT) {
              Text('恢复默认')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .margin({ right: 8 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(DOCK_GLASS_STRENGTH_DEFAULT, true);
                })
            }
            Text(dockGlassStrengthTierLabel(this.dockGlowSlider) + ' · ' + String(this.dockGlowSlider) + '%')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Stack({ alignContent: Alignment.Bottom }) {
            Row() {
              Column({ space: 6 }) {
                Row().width('62%').height(10).borderRadius(5).backgroundColor('#38FFFFFF')
                Row().width('42%').height(8).borderRadius(4).backgroundColor('#24FFFFFF')
              }
              .layoutWeight(68)
              .height('100%')
              .padding({ left: 12, top: 34 })
              .alignItems(HorizontalAlign.Start)
              .linearGradient({
                angle: 135,
                colors: [['#0F172A', 0.0], ['#1E293B', 0.55], ['#312E81', 1.0]]
              })

              Column({ space: 6 }) {
                Row().width('66%').height(10).borderRadius(5).backgroundColor('#4D0F172A')
                Row().width('46%').height(8).borderRadius(4).backgroundColor('#280F172A')
              }
              .layoutWeight(32)
              .height('100%')
              .padding({ right: 12, top: 34 })
              .alignItems(HorizontalAlign.End)
              .linearGradient({
                angle: 135,
                colors: [['#DBEAFE', 0.0], ['#FCE7F3', 0.55], ['#FEF3C7', 1.0]]
              })
            }
            .width('100%')
            .height('100%')

            Row() {
              Text(this.dockGlowSlider >= DOCK_GLASS_INVERT_THRESHOLD ? '自动随底色变深反色' : '固定高对比磨砂')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxFontScale(1.1)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#730F172A')
              Blank()
            }
            .width('100%')
            .position({ x: 0, y: 8 })
            .padding({ left: 10, right: 10 })

            Row({ space: 8 }) {
              Row() {
                Column({ space: 2 }) {
                  SymbolGlyph($r('sys.symbol.house_fill')).fontSize(15).maxFontScale(1.1).fontColor([Tokens.accent])
                  Text('首页').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Bold).fontColor(Tokens.accent)
                }
                .layoutWeight(1)
                .height('100%')
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 2 }) {
                  SymbolGlyph($r('sys.symbol.bolt')).fontSize(15).maxFontScale(1.1).fontColor([this.dockPreviewTabFg(this.dockGlowSlider)])
                  Text('动态').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Medium).fontColor(this.dockPreviewTabFg(this.dockGlowSlider))
                }
                .layoutWeight(1)
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 2 }) {
                  SymbolGlyph($r('sys.symbol.person')).fontSize(15).maxFontScale(1.1).fontColor([this.dockPreviewTabFg(this.dockGlowSlider)])
                  Text('我的').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Medium).fontColor(this.dockPreviewTabFg(this.dockGlowSlider))
                }
                .layoutWeight(1)
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
              }
              .width(196)
              .height(44)
              .padding({ left: 4, right: 4, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.dockPreviewCapsuleBg(this.dockGlowSlider))
              .backgroundEffect(Mat.dockPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(16)
                  .maxFontScale(1.1)
                  .fontColor([this.dockPreviewOrbFg(this.dockGlowSlider)])
              }
              .width(44)
              .height(44)
              .borderRadius(22)
              .backgroundColor(this.dockPreviewOrbBg(this.dockGlowSlider))
              .backgroundEffect(Mat.dockPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })
            }
            .margin({ bottom: 12 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .height(116)
          .borderRadius(Tokens.rCard)
          .border({ width: 0.5, color: Tokens.line })
          .clip(true)

          Text(this.dockGlowDescOf(this.dockGlowSlider))
            .fontSize(11.5)
            .lineHeight(17)
            .fontColor(Tokens.dim)
            .maxFontScale(1.15)
            .width('100%')

          if (!this.dockGlowActive()) {
            Row({ space: 10 }) {
              Text('当前为经典实色 / 流畅档，切换为「沉浸光感」皮肤后即时生效。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(Tokens.warn)
                .maxFontScale(1.15)
                .layoutWeight(1)
              Text('立即启用')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.hdsOn = true;
                    c.materialQuality = 'exquisite';
                  });
                  Toast.ok('已切换至「沉浸光感 · 液态玻璃」皮肤');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
          }

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus')).fontSize(15).maxFontScale(1.1).fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextVal: number = Math.max(DOCK_GLASS_STRENGTH_MIN, this.dockGlowSlider - 5);
                this.commitDockGlassStrength(nextVal, false);
              })

              Slider({
                value: this.dockGlowSlider,
                min: DOCK_GLASS_STRENGTH_MIN,
                max: DOCK_GLASS_STRENGTH_MAX,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .blockColor('#FFFFFF')
                .trackColor(Tokens.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(
                    DOCK_GLASS_STRENGTH_MIN,
                    Math.min(DOCK_GLASS_STRENGTH_MAX, Math.round(v / 5) * 5)
                  );
                  this.dockGlowSlider = snapped;
                  if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    Haptics.tick();
                    this.commitDockGlassStrength(snapped, false);
                  } else if (mode === SliderChangeMode.Moving) {
                    AppStorage.setOrCreate('dockGlassStrength', snapped);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus')).fontSize(15).maxFontScale(1.1).fontColor([Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextVal: number = Math.min(DOCK_GLASS_STRENGTH_MAX, this.dockGlowSlider + 5);
                this.commitDockGlassStrength(nextVal, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('0% 磨砂').fontSize(11).fontColor(Tokens.dim2).maxFontScale(1.1)
              Blank()
              Text('60% 开启自动反色')
                .fontSize(11)
                .fontColor(this.dockGlowSlider >= DOCK_GLASS_INVERT_THRESHOLD ? Tokens.accent : Tokens.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('100% 极致').fontSize(11).fontColor(Tokens.dim2).maxFontScale(1.1)
            }
            .width('100%')
            .padding({ left: 42, right: 42 })
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(DOCK_GLASS_PRESETS, (p: DockGlassPreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.dockGlowSlider === p.strength ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.dockGlowSlider === p.strength ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.dockGlowSlider === p.strength ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(p.strength, false);
                })
            }, (p: DockGlassPreset) => 'adv_dg_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 580 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '高级视觉与光感',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll() {
          Column({ space: 9 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 顶部功耗说明与一键省电快捷卡
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text('功耗与渲染说明')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Text('本页集中管理实时液态玻璃折射、顶部羽化模糊与高帧动效等影响功耗的视觉特性，当前已开 ' +
                  countPowerVisualSwitches(this.cfg) + ' / 4 项可选进阶光感。')
                  .fontSize(11.5)
                  .lineHeight(16.5)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (countPowerVisualSwitches(this.cfg) > 0) {
                Text('一键省电')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 11, right: 11, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.applyPowerSavingVisuals();
                  })
              } else {
                Text('省电推荐')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .alignItems(VerticalAlign.Center)

            // 1. 皮肤与光感基础
            SettingsGroupTitle({
              label: '皮肤与光感档位',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_skin', 40)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_g_skin', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.rectangle_stack'),
                title: '视觉皮肤',
                subtitle: '沉浸光感（液态玻璃实时折射） / 经典实色（极致省电）',
                valueText: this.hdsOn ? '沉浸光感' : '经典实色',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.skinPopupOpen = true; }
              })
                .bindPopup(
                  this.skinPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.skinPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.skinPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true)
                  )
                )
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.paintbrush'),
                title: '沉浸光感材质',
                subtitle: '精美（高饱和折射） / 轻柔 / 流畅（关闭实时 GPU 模糊）',
                valueText: this.optionLabel(MATERIAL_OPTIONS, this.cfg.materialQuality),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('material'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.sun_max'),
                title: '底部沉浸光感强度',
                subtitle: '自由调节底栏液态玻璃通透度与随底色变深反色强度',
                valueText: this.dockGlowActive()
                  ? dockGlassStrengthSummary(this.cfg.dockGlassStrength)
                  : '实色模式未启用',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('dockGlass'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_c_skin', n); })

            // 2. 全局与二级界面羽化模糊（功耗相关）
            SettingsGroupTitle({
              label: '顶栏与二级界面羽化模糊',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_blur', 220)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_g_blur', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_stack'),
                title: '顶部栏羽化模糊遮罩',
                subtitle: '在首页、动态、我的及收藏/追番影视/稍后再看/历史/缓存等二级界面顶部叠加渐进羽化模糊（默认关闭，开启增加离屏模糊功耗）',
                isOn: this.cfg.topBarGlassMask,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.topBarGlassMask = v;
                    c.topBarGlassMaskMigratedV2 = true;
                  });
                  Toast.ok(v ? '已开启顶部栏羽化模糊遮罩' : '已关闭顶部栏羽化模糊遮罩');
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索结果页沉浸效果',
                subtitle: '在搜索后的二级结果页顶部栏目叠加增强羽化玻璃沉浸层（默认关闭，开启可能增加一定功耗）',
                isOn: this.cfg.searchResultImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.searchResultImmersive = v; });
                  Toast.info(v ? '已开启搜索结果页沉浸效果（可能增加一定功耗）' : '已关闭搜索结果页沉浸效果');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_c_blur', n); })

            // 3. 播放界面沉浸光感（功耗相关）
            SettingsGroupTitle({
              label: '播放界面光感（功耗相关）',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_player', 380)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_g_player', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.play_circle_fill'),
                title: '播放画面控制按钮样式',
                subtitle: '原始黑色模糊（默认省电） / 沉浸光感按钮（播放页与竖屏连刷画面按钮升级为实时折射光感，增加额外功耗）',
                valueText: this.cfg.playerControlsImmersive ? '沉浸光感' : '原始黑色模糊',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onTap: () => { this.playerCtrlPopupOpen = true; }
              })
                .bindPopup(
                  this.playerCtrlPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.playerCtrlPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.playerCtrlPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true)
                  )
                )
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.sun_max'),
                title: '播放页信息区按钮沉浸光感',
                subtitle: '为播放页标签栏、评论筛选区与右下发布按钮适配一级界面同款实时折射光感（默认关闭，开启即认可额外渲染功耗增加）',
                isOn: this.cfg.playerPanelImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerPanelImmersive = v; });
                  if (v) {
                    if (!this.hdsOn || this.cfg.materialQuality === 'smooth') {
                      Toast.info('已开启播放页信息区沉浸光感（需视觉皮肤为「沉浸光感」且非流畅档生效，将增加额外功耗）');
                    } else {
                      Toast.info('已开启播放页信息区沉浸光感（将增加额外渲染功耗）');
                    }
                  } else {
                    Toast.ok('已关闭播放页信息区沉浸光感');
                  }
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_c_player', n); })

            // 4. 动效与转场（功耗相关）
            SettingsGroupTitle({
              label: '动效与转场',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_motion', 520)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_g_motion', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.wand_and_stars'),
                title: '交互动效',
                subtitle: '灵动（瀑布绽放/180°旋正/顶栏横扫） / 经典（更省电克制）',
                valueText: this.optionLabel(MOTION_OPTIONS, this.cfg.motionMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onTap: () => { this.motionPopupOpen = true; }
              })
                .bindPopup(
                  this.motionPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.motionPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.motionPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true)
                  )
                )
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.bolt_fill'),
                title: '条目入场动效',
                subtitle: '首页卡片加载入场动画（缩放展开 / 微亮落位 / 上浮 / 关闭）',
                valueText: this.optionLabel(ANIM_OPTIONS, this.cfg.itemEnterAnim),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onTap: () => { this.openSheet('anim'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '一镜到底转场',
                subtitle: '视频卡片进播放页、搜索页弹出展开与查看大图平滑归位（涉及实时离屏快照，关闭则使用默认转场）',
                isOn: this.cfg.longTakeTransitionOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.longTakeTransitionOn = v; });
                  Toast.ok(v ? '已开启一镜到底转场' : '已关闭一镜到底，恢复默认转场');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('av_c_motion', n); })

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            if (this.activeSheet === 'dockGlass' && this.dockGlowSlider !== this.cfg.dockGlassStrength) {
              this.commitDockGlassStrength(this.dockGlowSlider, false);
            }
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
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

const ICON_PAGE_TABS: SegmentOption[] = [
  { id: 'presets', label: '精选预设' },
  { id: 'custom', label: '自由定制' }
];

/** 响应式分层应用图标预览组件（@Prop 驱动，确保样式/配色切换时实时重绘） */
@Component
struct LayeredAppIconBadge {
  @Prop styleId: string = 'play_tv';
  @Prop bgId: string = 'pink';
  @Prop sizeVp: number = 60;
  @Prop radiusVp: number = 15;
  @Prop elevated: boolean = false;
  @Prop previewDark: boolean = false;
  @StorageLink('themeDark') themeDark: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image(AppIconCatalog.visualOf(this.styleId, this.bgId).bgRes)
        .width(this.sizeVp)
        .height(this.sizeVp)
        .objectFit(ImageFit.Cover)
      Image(AppIconCatalog.visualOf(this.styleId, this.bgId).fgRes)
        .width(this.sizeVp)
        .height(this.sizeVp)
        .objectFit(ImageFit.Contain)
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .borderRadius(this.radiusVp)
    .clip(true)
    .border({
      width: this.bgId === 'white' ? 0.8 : 0.5,
      color: this.bgId === 'white'
        ? (this.themeDark || (this.elevated && this.previewDark) ? '#36FFFFFF' : '#240F172A')
        : (this.themeDark ? '#24FFFFFF' : '#140F172A')
    })
    .shadow(this.elevated
      ? {
        radius: 18,
        color: this.previewDark ? '#6B000000' : '#2E0F172A',
        offsetX: 0,
        offsetY: 7
      }
      : undefined)
  }
}

/**
 * 应用图标自定义与样式切换页：
 * - 基于 HarmonyOS API 26 bundleManager.setAlternateIcon，全量采用规范分层图标（不透明背景层 + 透明前景层）；
 * - 提供桌面实时壁纸预览台（浅色/深色壁纸切换）、9 款精选预设一键切换，以及 5 款图标样式 × 10 款背景配色共 50 种自由组合定制；
 * - 支持一键匹配当前应用主题色，并在切换后反查系统 BMS 核验真实生效状态。
 */
@Component
export struct SettingsAppIconPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private selectedIcon: string = PrefsStore.settings().appIcon;
  @State private activeTab: string = 'presets';
  @State private draftStyle: string = 'play_tv';
  @State private draftBg: string = 'pink';
  @State private previewDark: boolean = false;
  @State private switching: boolean = false;
  @State private currentAccentId: string = PrefsStore.settings().accentId;
  @State private registeredCount: number = 0;
  @State private statusNote: string = '正在读取系统图标状态...';

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.selectedIcon = cfg.appIcon;
    this.currentAccentId = cfg.accentId;
    this.previewDark = this.themeDark;
    this.syncDraftFromIconName(cfg.appIcon);
    this.syncSystemIconState();
  }

  private syncDraftFromIconName(iconName: string): void {
    const combo: ParsedIconCombo = AppIconCatalog.parseIconName(iconName);
    this.draftStyle = combo.styleId;
    this.draftBg = combo.bgId;
  }

  private draftIconName(): string {
    return AppIconCatalog.iconNameOf(this.draftStyle, this.draftBg);
  }

  private isDraftApplied(): boolean {
    return this.draftIconName() === this.selectedIcon;
  }

  private syncSystemIconState(): void {
    try {
      bundleManager.getAlternateIcons().then((list: Array<bundleManager.AlternateIconInfo>) => {
        let active: string = '';
        for (let i = 0; i < list.length; i++) {
          if (list[i].enabled) {
            active = list[i].iconName;
            break;
          }
        }
        this.registeredCount = list.length;
        this.selectedIcon = active;
        this.syncDraftFromIconName(active);
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.appIcon !== active) {
          cfg.appIcon = active;
          PrefsStore.saveSettings(cfg);
        }
        const totalAvail: number = list.length + 1;
        this.statusNote = '系统已就绪 · 当前桌面图标：' + AppIconCatalog.displayNameOf(active)
          + '（共支持 ' + totalAvail + ' 款分层图标）';
      }).catch((err: BusinessError) => {
        if (err.code === 17700311) {
          this.statusNote = '检测到应用分身环境，系统暂不支持切换分身图标';
        } else {
          this.statusNote = '系统查询图标状态返回（' + err.code + '）：' + err.message;
        }
      });
    } catch (_e) {
      this.statusNote = '当前系统版本暂不支持 API 26 本地备用图标切换';
    }
  }

  private matchCurrentAccentColor(): void {
    Haptics.tick();
    const matchedBg: string = AppIconCatalog.bgIdForAccent(this.currentAccentId);
    this.draftBg = matchedBg;
    this.activeTab = 'custom';
    Toast.info('已匹配当前主题色「' + AppIconCatalog.bgNameOf(matchedBg) + '」，点击应用即可生效');
  }

  private async pickIcon(name: string): Promise<void> {
    if (this.switching) {
      return;
    }
    this.syncDraftFromIconName(name);
    if (name === this.selectedIcon && this.registeredCount > 0) {
      Haptics.tick();
      Toast.info('当前已在使用「' + AppIconCatalog.displayNameOf(name) + '」桌面图标');
      return;
    }
    this.switching = true;
    Haptics.confirm();
    try {
      await bundleManager.setAlternateIcon(name);
      // 立即反查系统 BMS 确认真实生效状态，避免假成功
      let verified: string = name;
      try {
        const list: Array<bundleManager.AlternateIconInfo> = await bundleManager.getAlternateIcons();
        this.registeredCount = list.length;
        verified = '';
        for (let i = 0; i < list.length; i++) {
          if (list[i].enabled) {
            verified = list[i].iconName;
            break;
          }
        }
      } catch (_ve) {
      }
      this.selectedIcon = verified;
      this.syncDraftFromIconName(verified);
      const cfg: AppSettings = PrefsStore.settings();
      cfg.appIcon = verified;
      PrefsStore.saveSettings(cfg);
      this.statusNote = '切换已生效 · 当前桌面图标：' + AppIconCatalog.displayNameOf(verified) + '（返回桌面即可看到新图标）';
      Haptics.success();
      Toast.ok('已切换为「' + AppIconCatalog.displayNameOf(verified) + '」桌面图标');
    } catch (e) {
      const err = e as BusinessError;
      if (err.code === 17700309 && name === '') {
        this.selectedIcon = '';
        this.syncDraftFromIconName('');
        const cfg: AppSettings = PrefsStore.settings();
        cfg.appIcon = '';
        PrefsStore.saveSettings(cfg);
        this.statusNote = '当前已为「经典默认」桌面图标';
        Toast.ok('当前已为默认桌面图标');
      } else if (err.code === 17700310) {
        this.statusNote = '切换被系统拒绝（17700310）：请检查是否开启了自定义桌面主题或应用分身，切换回系统默认主题后重试';
        Toast.err('自定义主题或分身下暂不支持更换图标（17700310）');
      } else if (err.code === 17700308) {
        this.statusNote = '图标名称未在安装包中注册（17700308），请重新覆盖安装最新版本';
        Toast.err('图标资源未注册（17700308）');
      } else {
        const codeStr: string = err.code !== undefined ? String(err.code) : '不支持';
        this.statusNote = '切换失败（' + codeStr + '）：' + (err.message !== undefined ? err.message : '系统未支持该接口');
        Toast.err('图标切换失败（' + codeStr + '）');
      }
    }
    this.switching = false;
  }

  private heroSubtitle(): string {
    const title: string = AppIconCatalog.displayNameOf(this.draftIconName());
    const comboLabel: string = AppIconCatalog.styleNameOf(this.draftStyle) + ' · ' + AppIconCatalog.bgNameOf(this.draftBg);
    if (title !== comboLabel) {
      return comboLabel;
    }
    return AppIconCatalog.styleDescOf(this.draftStyle) + ' · 原生分层图标';
  }

  @Builder
  heroPreviewCard() {
    Column({ space: 0 }) {
      // 模拟鸿蒙桌面壁纸预览区
      Stack({ alignContent: Alignment.TopEnd }) {
        Column({ space: 8 }) {
          LayeredAppIconBadge({
            styleId: this.draftStyle,
            bgId: this.draftBg,
            sizeVp: 80,
            radiusVp: 19,
            elevated: true,
            previewDark: this.previewDark
          })

          Text('BalaBala')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.previewDark ? '#F4F6FA' : '#18191C')
            .textShadow({
              radius: 4,
              color: this.previewDark ? '#80000000' : '#40FFFFFF',
              offsetX: 0,
              offsetY: 1
            })
        }
        .width('100%')
        .padding({ top: 24, bottom: 18 })
        .alignItems(HorizontalAlign.Center)
        .justifyContent(FlexAlign.Center)

        // 右上角壁纸明暗预览切换胶囊
        Row({ space: 4 }) {
          SymbolGlyph(this.previewDark ? $r('sys.symbol.moon') : $r('sys.symbol.sun_max'))
            .fontSize(12)
            .fontColor([this.previewDark ? '#E2E8F0' : '#334155'])
          Text(this.previewDark ? '深色壁纸' : '浅色壁纸')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.previewDark ? '#E2E8F0' : '#334155')
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .margin({ top: 10, right: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.previewDark ? '#42000000' : '#B8FFFFFF')
        .border({ width: 0.5, color: this.previewDark ? '#30FFFFFF' : '#240F172A' })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          this.previewDark = !this.previewDark;
        })
      }
      .width('100%')
      .linearGradient({
        angle: 135,
        colors: this.previewDark
          ? [['#141A2C', 0.0], ['#1D1730', 0.52], ['#10131B', 1.0]]
          : [['#E8F1FF', 0.0], ['#F7ECFF', 0.52], ['#FFEBF2', 1.0]]
      })

      // 预览详情与快捷操作栏
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(AppIconCatalog.displayNameOf(this.draftIconName()))
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text(this.heroSubtitle())
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(this.isDraftApplied() ? '桌面已生效' : '预览中')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isDraftApplied() ? Tokens.accent : Tokens.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.isDraftApplied() ? Tokens.accentSoft : Tokens.surface2)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          if (!this.isDraftApplied()) {
            Text(this.switching ? '正在切换...' : '应用为桌面图标')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .opacity(this.switching ? 0.65 : 1)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                void this.pickIcon(this.draftIconName());
              })
          } else {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.paintpalette'))
                .fontSize(14)
                .fontColor([Tokens.accent])
              Text('匹配当前主题色')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              this.matchCurrentAccentColor();
            })

            if (this.selectedIcon !== '') {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                  .fontSize(13)
                  .fontColor([Tokens.dim])
                Text('恢复默认')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
              }
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                void this.pickIcon('');
              })
            }
          }
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 14 })
    }
    .width('100%')
    .borderRadius(Tokens.rLg)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .clip(true)
  }

  @Builder
  presetCard(preset: IconPresetSpec) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        LayeredAppIconBadge({
          styleId: preset.styleId,
          bgId: preset.bgId,
          sizeVp: 60,
          radiusVp: 15,
          elevated: false,
          previewDark: false
        })

        if (this.selectedIcon === preset.iconName) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(11)
              .fontColor(['#FFFFFF'])
          }
          .width(20)
          .height(20)
          .borderRadius(10)
          .backgroundColor(Tokens.accent)
          .border({ width: 1.5, color: Tokens.surface })
          .translate({ x: 3, y: 3 })
        }
      }
      .width(64)
      .height(64)

      Text(preset.title)
        .fontSize(12.5)
        .fontWeight(this.selectedIcon === preset.iconName ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedIcon === preset.iconName ? Tokens.accent : Tokens.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Text(preset.subtitle)
        .fontSize(10.5)
        .fontColor(Tokens.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('31.5%')
    .margin({ bottom: 10 })
    .padding({ left: 6, right: 6, top: 12, bottom: 11 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.selectedIcon === preset.iconName ? Tokens.accentTintCard : Tokens.surface2)
    .border({
      width: this.selectedIcon === preset.iconName ? 1.5 : 0.5,
      color: this.selectedIcon === preset.iconName ? Tokens.accent : Tokens.lineSoft
    })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      void this.pickIcon(preset.iconName);
    })
  }

  @Builder
  customStudioPanel() {
    Column({ space: 12 }) {
      // 第 1 步：选择图标样式（5 款）
      Column({ space: 10 }) {
        Row() {
          Text('图标样式')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('5 款分层图案')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(ICON_STYLES, (st: IconStyleSpec) => {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                LayeredAppIconBadge({
                  styleId: st.id,
                  bgId: this.draftBg,
                  sizeVp: 52,
                  radiusVp: 13,
                  elevated: false,
                  previewDark: false
                })
                if (this.draftStyle === st.id) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(10)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(18)
                  .height(18)
                  .borderRadius(9)
                  .backgroundColor(Tokens.accent)
                  .border({ width: 1.5, color: Tokens.surface })
                  .translate({ x: 3, y: 3 })
                }
              }
              .width(56)
              .height(56)

              Text(st.name)
                .fontSize(12)
                .fontWeight(this.draftStyle === st.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.draftStyle === st.id ? Tokens.accent : Tokens.fg)
                .maxLines(1)

              Text(st.desc)
                .fontSize(10)
                .fontColor(Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('33.3%')
            .padding({ left: 4, right: 4, top: 8, bottom: 8 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.draftStyle === st.id ? Tokens.accentSoft : Color.Transparent)
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              this.draftStyle = st.id;
            })
          }, (st: IconStyleSpec) => 'st_' + st.id + '_' + this.draftBg + '_' + (this.draftStyle === st.id ? '1' : '0'))
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 14, bottom: 10 })
      .borderRadius(Tokens.rLg)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))

      // 第 2 步：选择背景配色（10 款）
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text('背景配色')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('匹配主题色')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.matchCurrentAccentColor();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(ICON_BGS, (bg: IconBgSpec) => {
            Column({ space: 5 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(38)
                  .height(38)
                  .borderRadius(19)
                  .linearGradient({
                    angle: 135,
                    colors: [[bg.swatchTop, 0.0], [bg.swatchBottom, 1.0]]
                  })
                  .border({
                    width: bg.isLightBg ? 0.8 : 0.5,
                    color: bg.isLightBg
                      ? (this.themeDark ? '#45FFFFFF' : '#300F172A')
                      : '#1F000000'
                  })
                if (this.draftBg === bg.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(16)
                    .fontColor([bg.isLightBg ? '#FB7299' : '#FFFFFF'])
                }
              }
              .width(46)
              .height(46)
              .borderRadius(23)
              .border({
                width: this.draftBg === bg.id ? 2 : 0,
                color: this.draftBg === bg.id ? Tokens.accent : Color.Transparent
              })

              Text(bg.name)
                .fontSize(11)
                .fontWeight(this.draftBg === bg.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.draftBg === bg.id ? Tokens.accent : Tokens.dim)
                .maxLines(1)
            }
            .width('20%')
            .padding({ top: 4, bottom: 8 })
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.draftBg = bg.id;
            })
          }, (bg: IconBgSpec) => 'bg_' + bg.id + '_' + (this.draftBg === bg.id ? '1' : '0'))
        }
        .width('100%')

        // 底部便捷应用按钮（小屏无需回滚到顶部即可一键生效）
        Text(this.switching
          ? '正在应用到桌面...'
          : (this.isDraftApplied()
            ? '当前组合已在桌面生效'
            : ('应用「' + AppIconCatalog.displayNameOf(this.draftIconName()) + '」到桌面')))
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isDraftApplied() ? Tokens.dim : Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.isDraftApplied() ? Tokens.surface2 : Tokens.accent)
          .opacity(this.switching ? 0.65 : 1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (!this.switching) {
              void this.pickIcon(this.draftIconName());
            }
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 14, bottom: 14 })
      .borderRadius(Tokens.rLg)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
    }
    .width('100%')
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '应用图标',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column() {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            this.heroPreviewCard()

            SlidingSegment({
              options: ICON_PAGE_TABS,
              selected: this.activeTab,
              equalWidth: true,
              onSelect: (id: string) => {
                this.activeTab = id;
              }
            })

            if (this.activeTab === 'presets') {
              Column({ space: 10 }) {
                Row() {
                  Text('精选桌面图标')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text('点击立即切换')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')

                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
                  ForEach(CURATED_ICON_PRESETS, (preset: IconPresetSpec) => {
                    this.presetCard(preset)
                  }, (preset: IconPresetSpec) => 'preset_' + preset.iconName + '_' + (this.selectedIcon === preset.iconName ? '1' : '0'))
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 14, bottom: 6 })
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            } else {
              this.customStudioPanel()
            }

            Column({ space: 6 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.info_circle'))
                  .fontSize(14)
                  .fontColor([Tokens.accent])
                Text('生效状态与说明')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(this.statusNote)
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
                .lineHeight(18)
                .width('100%')

              Text('支持 5 款图标样式与 10 款背景配色共 ' + AppIconCatalog.TOTAL_COMBINATIONS + ' 种原生分层图标即时更换。若手机在「主题」中应用了包含本应用图标的第三方自定义主题，或处于应用分身环境，鸿蒙系统会拦截动态换标（17700310 / 17700311），切回系统官方主题后即可立即生效。注：受鸿蒙系统冷启动页机制限制，自定义图标仅作用于桌面与应用列表，冷启动页中心图标暂不支持随换标动态更换。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
