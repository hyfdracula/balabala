import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  FS_COMMENT_RIM_SHADOW_OFFSET_X_VP,
  FS_COMMENT_RIM_SHADOW_RADIUS_VP
} from './PlayerFsCommentMotion';
import { resolvePlayerPanelUsesSurfaceBg } from './PlayerInfoBoxStylePolicy';

/**
 * 横屏全屏侧边评论栏（供直板机横放/鼠标操控及大屏全屏态零旋屏看评论）：
 * - 独立抽离为轻量 `@Component`，避免膨胀 `PlayerPage.ets`；
 * - 顶部含评论标题、条数徽标、写评论入口与关闭按钮，主区通过 `@BuilderParam` 复用统一四端评论引擎 `PlayerCommentTabView`；
 * - 完整适配浅/深色、纯黑 OLED、全屏横屏安全区与右侧挖孔避让，全程不触发系统旋转。
 */
@Component
export struct PlayerFsCommentDrawer {
  @Prop drawerWidth: number = 356;
  @Prop commentCountText: string = '';
  @Prop rightSafePad: number = 0;
  @Prop topSafePad: number = 12;
  @Prop pal: ThemePalette = currentThemePalette();
  @Prop bodyTranslateX: number = 0;
  @Prop bodyOpacity: number = 1;
  @Prop showRimShadow: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('themeDark') themeDark: boolean = false;
  onClose: () => void = () => {};
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text('评论')
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
          if (this.commentCountText !== '') {
            Text(this.commentCountText)
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .maxLines(1)
          }
        }
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.pal.dim])
        }
        .id('player_fs_comment_close_btn')
        .accessibilityText('关闭横屏评论栏')
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
      }
      .width('100%')
      .padding({
        left: 14,
        right: Math.max(12, this.rightSafePad),
        top: Math.max(10, Math.min(16, this.topSafePad)),
        bottom: 8
      })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      Column() {
        this.content()
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ right: this.rightSafePad > 0 ? Math.min(18, Math.round(this.rightSafePad * 0.6)) : 0 })
      .translate({ x: this.bodyTranslateX })
      .opacity(this.bodyOpacity)
      .clip(true)
    }
    .id('player_fs_comment_drawer')
    .width(this.drawerWidth)
    .height('100%')
    .backgroundColor(resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg)
    .border({ width: { left: 0.5 }, color: this.pal.lineSoft })
    .shadow(this.showRimShadow
      ? { radius: FS_COMMENT_RIM_SHADOW_RADIUS_VP, color: '#40000000', offsetX: FS_COMMENT_RIM_SHADOW_OFFSET_X_VP, offsetY: 0 }
      : undefined)
    .clip(true)
    .onClick(() => {})
  }
}
