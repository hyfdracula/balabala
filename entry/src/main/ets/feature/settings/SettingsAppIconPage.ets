import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { columnsTemplateOf, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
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
import { Haptics } from '../../common/Haptics';
import {
  LAUNCH_SPLASH_COVER_CHOREO_DEFAULT,
  normalizeLaunchSplashCoverChoreo
} from '../../common/LaunchCoverChoreoPolicy';
import {
  LAUNCH_SPLASH_ICON_DEFAULT,
  LAUNCH_SPLASH_ICON_FOLLOW,
  LAUNCH_SPLASH_ICON_NONE,
  LAUNCH_SPLASH_MODE_OPTIONS,
  LaunchSplashIconMode,
  LaunchSplashModeOption,
  launchSplashIconModeDesc,
  launchSplashIconModeLabel,
  normalizeLaunchSplashIconMode
} from '../../common/LaunchSplashPolicy';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsBottomSpacer, SettingsHeader, VividSpinIcon,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsInsetRowPadH
} from './SettingsWidgets';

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
 * - 提供桌面实时壁纸预览台（浅色/深色壁纸切换）、13 款精选预设一键切换，以及 7 款图标样式 × 10 款背景配色共 70 种自由组合定制（含纯线单色与白框手绘字标风格）；
 * - 支持一键匹配当前应用主题色，并在切换后反查系统 BMS 核验真实生效状态；同步监听 settingsRev 与 onShown。
 */
@Component
export struct SettingsAppIconPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_icon');
  @Prop anchorId: string = '';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private selectedIcon: string = PrefsStore.settings().appIcon;
  @State private launchSplashMode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(PrefsStore.settings().launchSplashIconMode);
  @State private launchCoverChoreo: boolean = normalizeLaunchSplashCoverChoreo(PrefsStore.settings().launchSplashCoverChoreo);
  @State private activeTab: string = 'presets';
  @State private draftStyle: string = 'play_tv';
  @State private draftBg: string = 'pink';
  @State private previewDark: boolean = false;
  @State private switching: boolean = false;
  @State private currentAccentId: string = PrefsStore.settings().accentId;
  @State private registeredCount: number = 0;
  @State private statusNote: string = '正在读取系统图标状态...';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private highlightTimer: number = -1;
  private anchorScrolled: boolean = false;

  aboutToAppear(): void {
    this.syncFromStore();
    this.previewDark = this.themeDark;
    this.syncSystemIconState();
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
    const cfg: AppSettings = PrefsStore.settings();
    this.selectedIcon = cfg.appIcon;
    this.launchSplashMode = normalizeLaunchSplashIconMode(cfg.launchSplashIconMode);
    this.launchCoverChoreo = normalizeLaunchSplashCoverChoreo(cfg.launchSplashCoverChoreo);
    this.currentAccentId = cfg.accentId;
    this.syncDraftFromIconName(cfg.appIcon);
  }

  private onSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.currentAccentId = cfg.accentId;
    this.launchSplashMode = normalizeLaunchSplashIconMode(cfg.launchSplashIconMode);
    this.launchCoverChoreo = normalizeLaunchSplashCoverChoreo(cfg.launchSplashCoverChoreo);
    if (!this.switching && cfg.appIcon !== this.selectedIcon) {
      this.selectedIcon = cfg.appIcon;
    }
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

  private selectLaunchSplashMode(mode: LaunchSplashIconMode): void {
    if (this.launchSplashMode === mode) {
      Haptics.tick();
      return;
    }
    Haptics.confirm();
    this.launchSplashMode = mode;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.launchSplashIconMode = mode;
    PrefsStore.saveSettings(cfg);
    if (mode === LAUNCH_SPLASH_ICON_NONE) {
      Toast.ok('已关闭启动页，下次打开将直接进入主页');
    } else {
      Toast.ok('冷启动画面已切换为「' + launchSplashIconModeLabel(mode) + '」');
    }
  }

  private toggleLaunchCoverChoreo(enabled: boolean): void {
    Haptics.tick();
    this.launchCoverChoreo = enabled;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.launchSplashCoverChoreo = enabled;
    PrefsStore.saveSettings(cfg);
    Toast.ok(enabled ? '已开启冷启动灵动封面汇聚' : '已切换为极简图标启动');
  }

  private previewLaunchSplash(): void {
    Haptics.tick();
    if (this.launchSplashMode === LAUNCH_SPLASH_ICON_NONE) {
      Toast.info('当前已关闭启动页，打开应用将直接进入主页');
      return;
    }
    const prevTick: number = AppStorage.get<number>(StorageKeys.LAUNCH_SPLASH_PREVIEW_TICK) ?? 0;
    AppStorage.setOrCreate(StorageKeys.LAUNCH_SPLASH_PREVIEW_TICK, Math.max(Date.now(), prevTick + 1));
  }

  private launchPreviewCombo(): ParsedIconCombo {
    if (this.launchSplashMode === LAUNCH_SPLASH_ICON_DEFAULT) {
      return { styleId: 'play_tv', bgId: 'pink' };
    }
    return AppIconCatalog.parseIconName(this.selectedIcon);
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

      Column({ space: 10 }) {
        Row({ space: 10 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.paintbrush'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('ic_c_hero', 0),
            glyphSize: 22,
            slotSize: 24
          })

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
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
    .clip(true)
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_hero', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('ic_c_hero')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_hero', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_hero', n); })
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
    .id('app_icon_preset_' + (preset.iconName === '' ? 'default' : preset.iconName))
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
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.paintbrush'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('ic_c_styles', 220),
            glyphSize: 20,
            slotSize: 22
          })
          Text('图标样式')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text(ICON_STYLES.length + ' 款分层图案')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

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
            .id('app_icon_style_' + st.id)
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
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_styles', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('ic_c_styles')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_styles', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_styles', n); })

      Column({ space: 10 }) {
        Row({ space: 8 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.paintpalette'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('ic_c_bgs', 400),
            glyphSize: 20,
            slotSize: 22
          })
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

        Grid() {
          ForEach(ICON_BGS, (bg: IconBgSpec) => {
            GridItem() {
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
              .width('100%')
              .id('app_icon_bg_' + bg.id)
              .padding({ top: 4, bottom: 8 })
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                this.draftBg = bg.id;
              })
            }
            .align(Alignment.TopStart)
          }, (bg: IconBgSpec) => 'bg_' + bg.id + '_' + (this.draftBg === bg.id ? '1' : '0'))
        }
        .columnsTemplate(columnsTemplateOf(5))
        .columnsGap(0)
        .rowsGap(0)
        .enableScrollInteraction(false)
        .scrollBar(BarState.Off)
        .clip(false)
        .width('100%')

        Text(this.switching
          ? '正在应用到桌面...'
          : (this.isDraftApplied()
            ? '当前组合已在桌面生效'
            : ('应用「' + AppIconCatalog.displayNameOf(this.draftIconName()) + '」到桌面')))
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isDraftApplied() ? Tokens.dim : Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .id('app_icon_apply_btn')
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
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_bgs', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('ic_c_bgs')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_bgs', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_bgs', n); })
    }
    .width('100%')
  }

  @Builder
  launchSplashCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        VividSpinIcon({
          symbol: $r('sys.symbol.bolt_circle'),
          entered: this.entered,
          cardDelay: this.cardDelayOf('ic_c_launch', 460),
          glyphSize: 20,
          slotSize: 22
        })
        Text('冷启动画面')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.bolt'))
            .fontSize(12)
            .fontColor([this.launchSplashMode === LAUNCH_SPLASH_ICON_NONE ? Tokens.dim2 : Tokens.accent])
          Text('预览效果')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.launchSplashMode === LAUNCH_SPLASH_ICON_NONE ? Tokens.dim2 : Tokens.accent)
        }
        .id('icon_launch_preview_btn')
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.launchSplashMode === LAUNCH_SPLASH_ICON_NONE ? Tokens.surface2 : Tokens.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .onClick(() => {
          this.previewLaunchSplash();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 12 }) {
        if (this.launchSplashMode === LAUNCH_SPLASH_ICON_NONE) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.circle'))
              .fontSize(18)
              .fontColor([Tokens.dim2])
          }
          .width(44)
          .height(44)
          .borderRadius(12)
          .backgroundColor(Tokens.surface2)
          .border({ width: 0.8, color: Tokens.line })
        } else {
          LayeredAppIconBadge({
            styleId: this.launchPreviewCombo().styleId,
            bgId: this.launchPreviewCombo().bgId,
            sizeVp: 44,
            radiusVp: 11,
            elevated: false,
            previewDark: this.themeDark
          })
        }

        Column({ space: 3 }) {
          Text(this.launchSplashMode === LAUNCH_SPLASH_ICON_FOLLOW
            ? ('当前跟随：' + AppIconCatalog.displayNameOf(this.selectedIcon))
            : launchSplashIconModeLabel(this.launchSplashMode))
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(launchSplashIconModeDesc(this.launchSplashMode))
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 9, bottom: 9 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)

      Row({ space: 8 }) {
        ForEach(LAUNCH_SPLASH_MODE_OPTIONS, (opt: LaunchSplashModeOption) => {
          Text(opt.label)
            .id('icon_launch_mode_' + opt.id)
            .fontSize(12)
            .fontWeight(this.launchSplashMode === opt.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.launchSplashMode === opt.id ? Tokens.accentInk : Tokens.fg)
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9, left: 6, right: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.launchSplashMode === opt.id ? Tokens.accent : Tokens.surface2)
            .border({
              width: this.launchSplashMode === opt.id ? 0 : 0.5,
              color: Tokens.lineSoft
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              this.selectLaunchSplashMode(opt.id);
            })
        }, (opt: LaunchSplashModeOption) => 'launch_mode_' + opt.id)
      }
      .width('100%')

      if (this.launchSplashMode !== LAUNCH_SPLASH_ICON_NONE) {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('灵动封面汇聚')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text('开屏浮现本地预缓存封面并 1:1 归位首页（自适应单列/多列）')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .lineHeight(15)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.launchCoverChoreo })
            .id('icon_launch_cover_choreo_toggle')
            .selectedColor(Tokens.accent)
            .onChange((isOn: boolean) => {
              if (isOn !== this.launchCoverChoreo) {
                this.toggleLaunchCoverChoreo(isOn);
              }
            })
        }
        .width('100%')
        .padding({ left: 10, right: 8, top: 8, bottom: 8 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
      }
    }
    .id('icon_launch_splash_card')
    .width('100%')
    .padding(14)
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
    .border(settingsGroupBorder(
      this.playerInfoBoxStyle,
      this.hdsOn,
      this.highlightAnchor === 'launch_splash',
      this.winWidthVp
    ))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_launch', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('ic_c_launch')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_launch', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_launch', n); })
    .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('launch_splash', n); })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '应用图标',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            this.heroPreviewCard()

            Row() {
              SlidingSegment({
                options: ICON_PAGE_TABS,
                selected: this.activeTab,
                equalWidth: true,
                onSelect: (id: string) => {
                  this.activeTab = id;
                }
              })
            }
            .id('app_icon_tab_segment')
            .width('100%')
            .padding({
              left: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)
            })

            if (this.activeTab === 'presets') {
              Column({ space: 10 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.square_grid_2x2'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('ic_c_presets', 220),
                    glyphSize: 20,
                    slotSize: 22
                  })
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
                .alignItems(VerticalAlign.Center)

                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
                  ForEach(CURATED_ICON_PRESETS, (preset: IconPresetSpec) => {
                    this.presetCard(preset)
                  }, (preset: IconPresetSpec) => 'preset_' + preset.iconName + '_' + (this.selectedIcon === preset.iconName ? '1' : '0'))
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 14, bottom: 6 })
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_presets', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('ic_c_presets')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_presets', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_presets', n); })
            } else {
              this.customStudioPanel()
            }

            this.launchSplashCard()

            Column({ space: 6 }) {
              Row({ space: 8 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.info_circle'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('ic_c_note', 540),
                  glyphSize: 18,
                  slotSize: 20
                })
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

              Text('支持 ' + ICON_STYLES.length + ' 款图标样式与 ' + ICON_BGS.length + ' 款背景配色共 ' + AppIconCatalog.TOTAL_COMBINATIONS + ' 种原生分层图标即时更换。若手机在「主题」中应用了包含本应用图标的第三方自定义主题，或处于应用分身环境，鸿蒙系统会拦截动态换标（17700310 / 17700311），切回系统官方主题后即可立即生效。冷启动画面默认自动跟随你在应用内或系统主题中设置的桌面图标，并自动校验四角蒙版完整性；也可在上方或「外观设置 -> 冷启动画面」选择「关闭启动页」，打开应用直接进入主页。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')
            }
            .width('100%')
            .padding(14)
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('ic_c_note', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('ic_c_note')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('ic_c_note', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('ic_c_note', n); })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp) })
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
