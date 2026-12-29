import { resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HomeBackgroundManager } from '../home/HomeBackgroundManager';
import {
  HOME_BG_COLOR_PRESETS,
  HOME_BG_DIM_DEFAULT,
  HOME_BG_MODE_COLOR,
  HOME_BG_MODE_LOCAL,
  HOME_BG_MODE_OFF,
  HOME_BG_MODE_RANDOM,
  HOME_BG_OPACITY_DEFAULT,
  HomeBgColorPreset,
  homeBgColorName,
  homeBgModeLabel,
  normalizeHomeBgColor,
  normalizeHomeBgDim,
  normalizeHomeBgMode,
  normalizeHomeBgOpacity,
  resolveHomeBgColorPresetId,
  resolveHomeBgEffectiveDim
} from '../home/HomeBackgroundRules';
import {
  PickOption,
  SettingsBottomSpacer,
  SettingsChipSelectorRow,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

const HOME_BG_MODE_OPTIONS: PickOption[] = [
  { id: HOME_BG_MODE_OFF, label: '关闭（默认）', desc: '保持原有首页外观' },
  { id: HOME_BG_MODE_LOCAL, label: '本地图片', desc: '从图库选择一张本地图片' },
  { id: HOME_BG_MODE_COLOR, label: '纯色', desc: '选择一种纯色作为首页背景' },
  { id: HOME_BG_MODE_RANDOM, label: '随机网络图', desc: '随机获取网络图片并缓存到本机' }
];

function buildHomeBgColorOptions(): PickOption[] {
  const out: PickOption[] = [];
  for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
    const p: HomeBgColorPreset = HOME_BG_COLOR_PRESETS[i];
    out.push({ id: p.id, label: p.name });
  }
  return out;
}

/**
 * 首页自定义背景设置子页：
 * - 支持本地图片 / 纯色 / 随机网络图片，提供透明度与遮罩暗化强度实时预览；
 * - 默认关闭保持既有首页外观；深色模式自动追加基础暗化保障可读性；所有关键控件带稳定语义 id。
 */
@Component
export struct SettingsHomeBackgroundPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_home_background');

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private previewLocalUri: string = '';
  @State private previewRandomUri: string = '';
  @State private opacitySlider: number = HOME_BG_OPACITY_DEFAULT;
  @State private dimSlider: number = HOME_BG_DIM_DEFAULT;
  @State private opacitySliding: boolean = false;
  @State private dimSliding: boolean = false;
  @State private pickingLocal: boolean = false;
  @State private randomLoading: boolean = false;
  @State private entered: boolean = true;
  @State private previewFailedSig: string = '';

  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private lastRev: number = -1;
  private pageDisposed: boolean = false;

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.syncFromStore();
    this.ensureRandomCached();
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
    this.pageDisposed = true;
    this.wave.cancelEnter();
    this.pageTrans.unbind();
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
    if (!this.opacitySliding) {
      this.opacitySlider = normalizeHomeBgOpacity(this.cfg.homeBgOpacity);
    }
    if (!this.dimSliding) {
      this.dimSlider = normalizeHomeBgDim(this.cfg.homeBgDim);
    }
    this.refreshPreview();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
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

  private refreshPreview(): void {
    this.previewLocalUri = HomeBackgroundManager.resolveImageUri(this.cfg.homeBgLocalPath);
    this.previewRandomUri = HomeBackgroundManager.resolveImageUri(this.cfg.homeBgRandomPath);
  }

  private ensureRandomCached(): void {
    if (normalizeHomeBgMode(this.cfg.homeBgMode) === HOME_BG_MODE_RANDOM &&
      this.cfg.homeBgRandomPath === '' && !this.randomLoading) {
      void this.refreshRandom(false);
    }
  }

  private currentMode(): string {
    return normalizeHomeBgMode(this.cfg.homeBgMode);
  }

  private currentOpacity(): number {
    return this.opacitySliding
      ? normalizeHomeBgOpacity(this.opacitySlider)
      : normalizeHomeBgOpacity(this.cfg.homeBgOpacity);
  }

  private currentDim(): number {
    return this.dimSliding ? normalizeHomeBgDim(this.dimSlider) : normalizeHomeBgDim(this.cfg.homeBgDim);
  }

  private effectiveDim(): number {
    return resolveHomeBgEffectiveDim(this.currentDim(), this.themeDark);
  }

  private previewUri(): string {
    const mode: string = this.currentMode();
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.previewLocalUri;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.previewRandomUri;
    }
    return '';
  }

  private previewImageVisible(): boolean {
    const uri: string = this.previewUri();
    return uri !== '' && this.previewFailedSig !== uri;
  }

  private localStatusText(): string {
    if (this.pickingLocal) {
      return '选择中...';
    }
    if (this.cfg.homeBgLocalPath !== '' && this.previewLocalUri !== '') {
      return '已选择';
    }
    return '去选择';
  }

  private randomStatusText(): string {
    if (this.randomLoading) {
      return '获取中...';
    }
    if (this.cfg.homeBgRandomPath !== '' && this.previewRandomUri !== '') {
      return '已缓存';
    }
    return '未获取';
  }

  private dimValueLabel(): string {
    const baseText: string = String(this.currentDim()) + '%';
    if (this.themeDark) {
      return baseText + '（深色实际 ' + String(this.effectiveDim()) + '%）';
    }
    return baseText;
  }

  private onPickMode(id: string): void {
    const nextMode = normalizeHomeBgMode(id);
    this.save((c: AppSettings) => {
      c.homeBgMode = nextMode;
    });
    this.refreshPreview();
    if (nextMode === HOME_BG_MODE_RANDOM) {
      if (this.cfg.homeBgRandomPath === '' || this.previewRandomUri === '') {
        void this.refreshRandom(true);
      }
    } else if (nextMode === HOME_BG_MODE_LOCAL) {
      if (this.cfg.homeBgLocalPath === '' || this.previewLocalUri === '') {
        Toast.info('请点击下方「选择本地图片」从图库挑选一张图片');
      }
    }
  }

  private onPickColor(id: string): void {
    for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
      if (HOME_BG_COLOR_PRESETS[i].id === id) {
        const hex: string = HOME_BG_COLOR_PRESETS[i].hex;
        this.save((c: AppSettings) => {
          c.homeBgColor = normalizeHomeBgColor(hex);
        });
        return;
      }
    }
  }

  private commitOpacity(value: number): void {
    const next: number = normalizeHomeBgOpacity(value);
    this.opacitySlider = next;
    this.opacitySliding = false;
    this.save((c: AppSettings) => {
      c.homeBgOpacity = next;
    });
  }

  private commitDim(value: number): void {
    const next: number = normalizeHomeBgDim(value);
    this.dimSlider = next;
    this.dimSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgDim = next;
    });
  }

  private async pickLocalImage(): Promise<void> {
    if (this.pickingLocal) {
      return;
    }
    this.pickingLocal = true;
    const res = await HomeBackgroundManager.pickLocalImage();
    this.pickingLocal = false;
    if (this.pageDisposed) {
      return;
    }
    if (res.cancelled) {
      return;
    }
    if (!res.ok) {
      Toast.err(res.errorMsg);
      return;
    }
    this.save((c: AppSettings) => {
      c.homeBgLocalPath = res.relativePath;
      c.homeBgMode = HOME_BG_MODE_LOCAL;
    });
    this.refreshPreview();
    Toast.ok('已设置首页本地背景');
  }

  private async refreshRandom(showToast: boolean): Promise<void> {
    if (this.randomLoading) {
      return;
    }
    this.randomLoading = true;
    const res = await HomeBackgroundManager.refreshRandomWallpaper();
    this.randomLoading = false;
    if (this.pageDisposed) {
      return;
    }
    if (!res.ok) {
      if (showToast) {
        Toast.err(res.errorMsg);
      }
      return;
    }
    this.save((c: AppSettings) => {
      c.homeBgRandomPath = res.relativePath;
    });
    this.refreshPreview();
    if (showToast) {
      Toast.ok('已更换随机网络背景');
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页背景',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  @Builder
  previewCard() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.currentMode() === HOME_BG_MODE_COLOR) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(normalizeHomeBgColor(this.cfg.homeBgColor))
            .opacity(this.currentOpacity() / 100)
        } else if (this.currentMode() === HOME_BG_MODE_LOCAL || this.currentMode() === HOME_BG_MODE_RANDOM) {
          if (this.previewImageVisible()) {
            Image(this.previewUri())
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.currentOpacity() / 100)
              .draggable(false)
              .onError(() => {
                this.previewFailedSig = this.previewUri();
              })
          }
        }
        if (this.currentMode() !== HOME_BG_MODE_OFF) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#000000')
            .opacity(this.effectiveDim() / 100)
        }
        if (this.currentMode() === HOME_BG_MODE_OFF) {
          Text('未启用自定义背景，首页保持默认外观')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .textAlign(TextAlign.Center)
            .padding({ left: 16, right: 16 })
        } else if ((this.currentMode() === HOME_BG_MODE_LOCAL || this.currentMode() === HOME_BG_MODE_RANDOM) &&
          !this.previewImageVisible()) {
          Text(this.currentMode() === HOME_BG_MODE_RANDOM
            ? (this.randomLoading ? '正在获取随机网络图片...' : '尚未获取到随机图片，请点击下方「换一张」')
            : (this.pickingLocal ? '正在读取图片...' : '尚未选择本地图片，请点击下方「选择本地图片」'))
            .fontSize(Tokens.fsCaption)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .padding({ left: 16, right: 16 })
        }
      }
      .id('settings_home_bg_preview')
      .width('100%')
      .height(150)
      .borderRadius(16)
      .clip(true)
      .backgroundColor(this.themeDark ? this.pal.surface2 : this.pal.bgEl)
      .border({ width: 0.5, color: this.pal.line })

      Row() {
        Text('首页背景预览')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.fg)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text(homeBgModeLabel(this.cfg.homeBgMode) +
          (this.currentMode() === HOME_BG_MODE_COLOR ? ' · ' + homeBgColorName(this.cfg.homeBgColor) : ''))
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 12 })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              SettingsGroupTitle({
                label: '首页背景',
                entered: this.entered,
                distanceVp: 0
              })

              Column() {
                this.previewCard()
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_preview')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_preview', n); })

              SettingsGroupTitle({
                label: '背景来源',
                entered: this.entered,
                distanceVp: this.cardDist('g_source', 140)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_source', n); })

              Column() {
                SettingsChipSelectorRow({
                  icon: $r('sys.symbol.picture_on_square'),
                  title: '背景来源',
                  subtitle: '可选择本地图片、纯色或随机网络图片；默认关闭保持原有首页外观',
                  options: HOME_BG_MODE_OPTIONS,
                  selectedId: normalizeHomeBgMode(this.cfg.homeBgMode),
                  idPrefix: 'settings_home_bg_mode',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_source', 180),
                  onPick: (id: string) => { this.onPickMode(id); }
                })

                if (this.currentMode() === HOME_BG_MODE_LOCAL) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.folder'),
                    title: this.cfg.homeBgLocalPath !== '' ? '更换本地图片' : '选择本地图片',
                    subtitle: this.cfg.homeBgLocalPath !== '' && this.previewLocalUri !== ''
                      ? '图片已保存到应用私有目录，重启后仍可继续使用（建议选择竖图）'
                      : '从系统图库选择一张图片作为首页背景，支持 JPG / PNG / WebP / GIF / BMP / HEIC',
                    valueText: this.localStatusText(),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onTap: () => { void this.pickLocalImage(); }
                  })
                    .id('settings_home_bg_pick_local_row')
                }

                if (this.currentMode() === HOME_BG_MODE_RANDOM) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_clockwise'),
                    title: this.randomLoading ? '正在获取随机网络图片...' : '换一张随机网络图片',
                    subtitle: '从 B 站热门视频封面中随机挑选并缓存到本机，无网络时保留上一张',
                    valueText: this.randomStatusText(),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onTap: () => {
                      if (!this.randomLoading) {
                        void this.refreshRandom(true);
                      }
                    }
                  })
                    .id('settings_home_bg_random_refresh_row')
                }

                if (this.currentMode() === HOME_BG_MODE_COLOR) {
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.paintpalette'),
                    title: '纯色配色',
                    subtitle: '选择一种基础底色作为首页背景',
                    options: buildHomeBgColorOptions(),
                    selectedId: resolveHomeBgColorPresetId(this.cfg.homeBgColor),
                    idPrefix: 'settings_home_bg_color',
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onPick: (id: string) => { this.onPickColor(id); }
                  })
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_source', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_source')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_source', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_source', n); })

              SettingsGroupTitle({
                label: '透明度与遮罩',
                entered: this.entered,
                distanceVp: this.cardDist('g_tune', 320)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_tune', n); })

              Column() {
                Column({ space: 4 }) {
                  Row() {
                    Text('背景透明度')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Blank()
                    Text(String(this.currentOpacity()) + '%')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .width('100%')

                  Slider({
                    value: this.opacitySlider,
                    min: 0,
                    max: 100,
                    step: 5,
                    style: SliderStyle.OutSet
                  })
                    .id('settings_home_bg_opacity_slider')
                    .width('100%')
                    .enabled(this.currentMode() !== HOME_BG_MODE_OFF)
                    .selectedColor(this.pal.accent)
                    .blockColor('#FFFFFF')
                    .trackColor(this.pal.surface3)
                    .onChange((v: number, mode: SliderChangeMode) => {
                      if (this.currentMode() === HOME_BG_MODE_OFF) {
                        return;
                      }
                      const snapped: number = normalizeHomeBgOpacity(v);
                      this.opacitySlider = snapped;
                      if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                        this.opacitySliding = true;
                      } else {
                        this.commitOpacity(snapped);
                      }
                    })

                  Row() {
                    Text('0% 隐藏')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                    Blank()
                    Text('100% 不透明')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 8 })

                SettingsDivider()

                Column({ space: 4 }) {
                  Row() {
                    Text('遮罩暗化强度')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Blank()
                    Text(this.dimValueLabel())
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .width('100%')

                  Slider({
                    value: this.dimSlider,
                    min: 0,
                    max: 100,
                    step: 5,
                    style: SliderStyle.OutSet
                  })
                    .id('settings_home_bg_dim_slider')
                    .width('100%')
                    .enabled(this.currentMode() !== HOME_BG_MODE_OFF)
                    .selectedColor(this.pal.accent)
                    .blockColor('#FFFFFF')
                    .trackColor(this.pal.surface3)
                    .onChange((v: number, mode: SliderChangeMode) => {
                      if (this.currentMode() === HOME_BG_MODE_OFF) {
                        return;
                      }
                      const snapped: number = normalizeHomeBgDim(v);
                      this.dimSlider = snapped;
                      if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                        this.dimSliding = true;
                      } else {
                        this.commitDim(snapped);
                      }
                    })

                  Row() {
                    Text('0% 无压暗')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                    Blank()
                    Text('100% 最深')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                  }
                  .width('100%')

                  Text(this.themeDark
                    ? '深色模式已自动额外叠加基础压暗（最高 90%），让卡片与文字在自定义背景上保持清晰可读'
                    : '深色模式下会自动额外叠加 18% 基础压暗，最高 90%，避免夜间浅色背景刺眼')
                    .fontSize(11)
                    .lineHeight(16)
                    .fontColor(this.pal.dim2)
                    .width('100%')
                    .padding({ top: 2 })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 14 })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_tune', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_tune')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_tune', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_tune', n); })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0
              ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) }
              : {})
            .padding({
              left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              top: 2
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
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
      this.ensureRandomCached();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
