import { Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';

/**
 * 播放控件「无弹幕视频帧截图」快捷圆钮（顶栏 / 底栏共用）：
 * - 独立 @Component 避免膨胀宿主 PlayerPage / LivePlayerPage，同时完整适配原生 TabBar 沉浸光感作用域（inScope）、
 *   三档材质、玻璃强度与无底框极简外观；
 * - 图标固定采用系统 `$r('sys.symbol.camera')` 与高对比前景策略，深浅主题与纯黑舞台下清晰可读。
 */
@Component
export struct PlayerScreenshotCtrlBtn {
  @Prop btnId: string = 'player_top_screenshot_btn';
  @Prop accessLabel: string = '截取无弹幕视频帧';
  @Prop btnSize: number = 34;
  @Prop iconSize: number = 17;
  @Prop legacyBg: string = '#55000000';
  @Prop immersive: boolean = false;
  @Prop inScope: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop minimalChrome: boolean = false;
  @Prop glassStrength: number = 1.0;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onTap: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.camera'))
        .fontSize(this.iconSize)
        .maxFontScale(1.15)
        .fontColor([this.minimalChrome
          ? '#FFFFFF'
          : Mat.videoCtrlIcon(this.immersive, this.inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier)])
        .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
    }
    .id(this.btnId)
    .accessibilityText(this.accessLabel)
    .width(this.btnSize)
    .height(this.btnSize)
    .borderRadius(this.btnSize / 2)
    .backgroundColor(this.minimalChrome
      ? Color.Transparent
      : Mat.videoCtrlBg(this.immersive, this.inScope, this.materialQuality, this.legacyBg))
    .backgroundEffect(this.minimalChrome
      ? undefined
      : Mat.videoCtrlEffect(this.immersive, this.inScope, this.materialQuality, this.glassStrength, false, this.playerGlassTier))
    .border(this.minimalChrome
      ? { width: 0, color: Color.Transparent }
      : Mat.videoCtrlBorder(this.immersive, this.inScope, this.materialQuality))
    .shadow(this.minimalChrome
      ? undefined
      : Mat.videoCtrlShadow(this.immersive, this.inScope, this.materialQuality))
    .systemMaterial(this.minimalChrome
      ? Mat.empty()
      : Mat.videoCtrl(this.immersive, true, this.inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .responseRegion({ x: -4, y: -4, width: this.btnSize + 8, height: this.btnSize + 8 })
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .onClick(() => {
      this.onTap();
    })
  }
}
