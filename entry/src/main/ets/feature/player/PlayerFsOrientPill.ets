import { Haptics } from '../../common/Haptics';
import { Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { VERTICAL_FS_PILL_HEIGHT_VP } from './PlayerFsOrientSwitchRules';

/** Story/播放工具箱快捷切换「竖屏横屏视频全屏按钮」持久化开关（立即热同步 Story 与播放页竖屏全屏）。 */
export function playerToggleVerticalLandscapeFsSetting(): void {
  const cfg: AppSettings = PrefsStore.settings();
  cfg.verticalLandscapeFsBtn = !cfg.verticalLandscapeFsBtn;
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo(cfg.verticalLandscapeFsBtn ? '已开启竖屏横屏视频全屏按钮' : '已隐藏竖屏横屏视频全屏按钮');
}

/** 播放工具箱/设置快捷切换「横竖屏全屏切换按钮」持久化开关（立即热同步播放页全屏底栏）。 */
export function playerToggleFsOrientSwitchSetting(): void {
  const cfg: AppSettings = PrefsStore.settings();
  cfg.playerFsOrientSwitchBtn = !cfg.playerFsOrientSwitchBtn;
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo(cfg.playerFsOrientSwitchBtn ? '已开启横竖屏全屏切换按钮' : '已隐藏横竖屏全屏切换按钮');
}

/** 播放工具箱/设置快捷切换「横屏视频顶栏竖屏刷按钮」持久化开关（立即热同步普通播放页顶栏）。 */
export function playerToggleLandscapeStoryBtnSetting(): void {
  const cfg: AppSettings = PrefsStore.settings();
  cfg.playerLandscapeStoryBtn = !cfg.playerLandscapeStoryBtn;
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo(cfg.playerLandscapeStoryBtn ? '已开启横屏视频顶栏「竖屏刷」按钮' : '已隐藏横屏视频顶栏「竖屏刷」按钮');
}

/** 播放工具箱/设置快捷切换「半屏下拉进入竖屏观看」持久化开关（立即热同步横屏信息区顶缘下拉按钮与画面中区下拉手势）。 */
export function playerToggleSwipeDownStorySetting(): void {
  const cfg: AppSettings = PrefsStore.settings();
  cfg.playerSwipeDownStory = !cfg.playerSwipeDownStory;
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo(cfg.playerSwipeDownStory ? '已开启半屏下拉进入竖屏观看' : '已关闭半屏下拉进入竖屏观看');
}

/**
 * 竖屏容器（Story 竖屏连刷 / PlayerPage 竖屏全屏）横屏视频正下方「全屏播放 / 横屏全屏」胶囊按钮：
 * - 统一外层 `WithTheme(DARK)` 暗色光学作用域，兼顾浅色/深色/纯黑 OLED 及三档材质在纯黑背景上的高可读性；
 * - 支持按压态防穿透回调（onTouchActive），杜绝在 Story 上点按按钮误触发底层长按 2x 加速。
 */
@Component
export struct VerticalFsLandscapePill {
  @Prop btnId: string = '';
  @Prop label: string = '全屏播放';
  @Prop accessLabel: string = '切换横屏全屏播放';
  @Prop immersive: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop controlScale: number = 1.0;
  @Prop minimalChrome: boolean = false;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onTap: () => void = () => {};
  onTouchActive: (active: boolean) => void = () => {};

  private scaledDim(base: number, minVal: number, maxVal: number): number {
    if (!Number.isFinite(this.controlScale) || Math.abs(this.controlScale - 1.0) < 0.001) {
      return base;
    }
    const v: number = Math.round(base * this.controlScale * 2) / 2;
    return Math.max(minVal, Math.min(maxVal, v));
  }

  private pillHeightVp(): number {
    return this.scaledDim(VERTICAL_FS_PILL_HEIGHT_VP * (this.minimalChrome ? 0.88 : 1.0), 24, 46);
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row({ space: this.scaledDim(6, 4, 8) }) {
        SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
          .fontSize(this.scaledDim(13.5, 10, 17.5))
          .maxFontScale(1.15)
          .fontColor([this.minimalChrome
            ? '#F2FFFFFF'
            : Mat.videoCtrlIcon(this.immersive, false, this.materialQuality, '#F2FFFFFF', undefined, this.playerGlassTier)])
          .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
        Text(this.label)
          .fontSize(this.scaledDim(13, 10, 16.5))
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.minimalChrome
            ? '#F2FFFFFF'
            : Mat.videoCtrlFg(this.immersive, false, this.materialQuality, '#F2FFFFFF', undefined, this.playerGlassTier))
          .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
          .maxLines(1)
      }
      .id(this.btnId)
      .accessibilityText(this.accessLabel)
      .height(this.pillHeightVp())
      .padding({
        left: this.minimalChrome ? this.scaledDim(10, 6, 14) : this.scaledDim(15, 10, 20),
        right: this.minimalChrome ? this.scaledDim(11, 6, 15) : this.scaledDim(16, 10, 21)
      })
      .borderRadius(this.pillHeightVp() / 2)
      .backgroundColor(this.minimalChrome
        ? Color.Transparent
        : Mat.videoCtrlBg(this.immersive, false, this.materialQuality, '#CC202124'))
      .backgroundEffect(this.minimalChrome
        ? undefined
        : Mat.videoCtrlEffect(this.immersive, false, this.materialQuality, undefined, false, this.playerGlassTier))
      .border(this.minimalChrome
        ? { width: 0, color: Color.Transparent }
        : Mat.videoCtrlBorder(this.immersive, false, this.materialQuality, { width: 0.6, color: '#3DFFFFFF' }))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersive, false, this.materialQuality))
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.onTouchActive(true);
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.onTouchActive(false);
        }
      })
      .onClick(() => {
        this.onTap();
      })
    }
  }
}

/**
 * 竖屏容器全宽透明定位宿主层（由 StoryPage 与 PlayerPage 共享，避免双端重复编排外层定位容器与穿透策略）。
 */
@Component
export struct PlayerPortraitToLandscapeOverlay {
  @Prop btnId: string = '';
  @Prop label: string = '全屏播放';
  @Prop accessLabel: string = '切换横屏全屏播放';
  @Prop topY: number = 0;
  @Prop overlayOpacity: number = 1;
  @Prop immersive: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop controlScale: number = 1.0;
  @Prop minimalChrome: boolean = false;

  onTap: () => void = () => {};
  onTouchActive: (active: boolean) => void = () => {};

  build() {
    Row() {
      VerticalFsLandscapePill({
        btnId: this.btnId,
        label: this.label,
        accessLabel: this.accessLabel,
        immersive: this.immersive,
        themeDark: this.themeDark,
        materialQuality: this.materialQuality,
        controlScale: this.controlScale,
        minimalChrome: this.minimalChrome,
        onTap: () => {
          this.onTap();
        },
        onTouchActive: (active: boolean) => {
          this.onTouchActive(active);
        }
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .position({ x: 0, y: this.topY })
    .opacity(this.overlayOpacity)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

/**
 * 播放页全屏控制栏「横屏全屏 <-> 竖屏全屏」快捷切换按钮（支持双行简洁底栏与单行经典底栏共用）：
 * - 横屏全屏宽栏位展示图标 +「竖屏」短字胶囊，窄栏位或竖屏全屏自动收敛为紧凑圆钮，杜绝底栏挤压溢出；
 * - 完整适配原生 TabBar 沉浸光感作用域（inScope）与三档材质。
 */
@Component
export struct PlayerFsOrientCtrlBtn {
  @Prop btnId: string = '';
  @Prop targetPortrait: boolean = true;
  @Prop showLabel: boolean = false;
  @Prop btnSize: number = 34;
  @Prop iconSize: number = 15;
  @Prop fontSize: number = 12;
  @Prop padH: number = 9;
  @Prop padV: number = 5.5;
  @Prop immersive: boolean = false;
  @Prop inScope: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop minimalChrome: boolean = false;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onTap: () => void = () => {};

  build() {
    if (this.showLabel) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.rectangle_portrait_rotate'))
          .fontSize(this.iconSize)
          .maxFontScale(1.15)
          .fontColor([this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlIcon(this.immersive, this.inScope, this.materialQuality, '#FFFFFF', undefined, this.playerGlassTier)])
          .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
        Text(this.targetPortrait ? '竖屏' : '横屏')
          .fontSize(this.fontSize)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlFg(this.immersive, this.inScope, this.materialQuality, '#FFFFFF', undefined, this.playerGlassTier))
          .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
          .maxLines(1)
      }
      .id(this.btnId)
      .accessibilityText(this.targetPortrait ? '切换竖屏全屏' : '切换横屏全屏')
      .padding({ left: this.padH, right: this.padH, top: this.padV, bottom: this.padV })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.minimalChrome ? Color.Transparent : Mat.videoCtrlBg(this.immersive, this.inScope, this.materialQuality, '#66000000'))
      .backgroundEffect(this.minimalChrome ? undefined : Mat.videoCtrlEffect(this.immersive, this.inScope, this.materialQuality, undefined, false, this.playerGlassTier))
      .border(this.minimalChrome ? { width: 0, color: Color.Transparent } : Mat.videoCtrlBorder(this.immersive, this.inScope, this.materialQuality))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersive, this.inScope, this.materialQuality))
      .systemMaterial(this.minimalChrome ? Mat.empty() : Mat.videoCtrl(this.immersive, true, this.inScope, this.themeDark, this.materialQuality, undefined, this.playerGlassTier))
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
      .onClick(() => {
        this.onTap();
      })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.rectangle_portrait_rotate'))
          .fontSize(this.iconSize)
          .maxFontScale(1.15)
          .fontColor([this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlIcon(this.immersive, this.inScope, this.materialQuality, '#FFFFFF', undefined, this.playerGlassTier)])
          .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
      }
      .id(this.btnId)
      .accessibilityText(this.targetPortrait ? '切换竖屏全屏' : '切换横屏全屏')
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(this.btnSize / 2)
      .backgroundColor(this.minimalChrome ? Color.Transparent : Mat.videoCtrlBg(this.immersive, this.inScope, this.materialQuality, '#66000000'))
      .backgroundEffect(this.minimalChrome ? undefined : Mat.videoCtrlEffect(this.immersive, this.inScope, this.materialQuality, undefined, false, this.playerGlassTier))
      .border(this.minimalChrome ? { width: 0, color: Color.Transparent } : Mat.videoCtrlBorder(this.immersive, this.inScope, this.materialQuality))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersive, this.inScope, this.materialQuality))
      .systemMaterial(this.minimalChrome ? Mat.empty() : Mat.videoCtrl(this.immersive, true, this.inScope, this.themeDark, this.materialQuality, undefined, this.playerGlassTier))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.onTap();
      })
    }
  }
}
