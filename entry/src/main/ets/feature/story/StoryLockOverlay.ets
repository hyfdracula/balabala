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
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onUnlock: () => void = () => {};

  build() {
    if (this.screenLocked && this.hintVisible) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.lock_fill'))
            .fontSize(22)
            .maxFontScale(1.15)
            .fontColor([Tokens.accent])
        }
        .id('story_unlock_btn')
        .accessibilityText('解锁屏幕')
        .width(46)
        .height(46)
        .borderRadius(23)
        .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, false, this.materialQuality, '#73000000'))
        .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, false, this.materialQuality, undefined, false, this.playerGlassTier))
        .border(Mat.videoCtrlBorder(this.immersiveActive, false, this.materialQuality))
        .shadow(Mat.videoCtrlShadow(this.immersiveActive, false, this.materialQuality))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .position({ x: 18, y: '44%' })
        .onClick(() => {
          this.onUnlock();
        })
      }
    }
  }
}
