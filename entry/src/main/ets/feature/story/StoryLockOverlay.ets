import { Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';

/**
 * Story 竖屏连刷防误触锁屏浮层（独立抽离自 StoryPage.ets，避免主文件膨胀）：
 * - 锁屏期间仅在轻触屏幕后短暂显示高对比度解锁键（WithTheme DARK 保障暗底可见度）；
 * - 点击解锁立即恢复上下滑切、双击点赞与全部播控操作。
 */
@Component
export struct StoryLockOverlay {
  @Prop screenLocked: boolean = false;
  @Prop hintVisible: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop orbSize: number = 46;
  @Prop iconSize: number = 22;
  @Prop minimalChrome: boolean = false;
  @Prop lockPosY: number = 44;
  @Prop lockEdgePadVp: number = 18;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onUnlock: () => void = () => {};

  build() {
    if (this.screenLocked && this.hintVisible) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.lock_fill'))
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([Tokens.accent])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
        }
        .id('story_unlock_btn')
        .accessibilityText('解锁屏幕')
        .width(this.orbSize)
        .height(this.orbSize)
        .borderRadius(this.orbSize / 2)
        .backgroundColor(this.minimalChrome
          ? '#40000000'
          : Mat.videoCtrlBg(this.immersiveActive, false, this.materialQuality, '#73000000'))
        .backgroundEffect(this.minimalChrome
          ? undefined
          : Mat.videoCtrlEffect(this.immersiveActive, false, this.materialQuality, undefined, false, this.playerGlassTier))
        .border(this.minimalChrome
          ? { width: 0, color: Color.Transparent }
          : Mat.videoCtrlBorder(this.immersiveActive, false, this.materialQuality))
        .shadow(this.minimalChrome
          ? undefined
          : Mat.videoCtrlShadow(this.immersiveActive, false, this.materialQuality))
        .responseRegion({ x: -6, y: -6, width: this.orbSize + 12, height: this.orbSize + 12 })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .position({ x: this.lockEdgePadVp, y: this.lockPosY + '%' })
        .onClick(() => {
          this.onUnlock();
        })
      }
    }
  }
}
