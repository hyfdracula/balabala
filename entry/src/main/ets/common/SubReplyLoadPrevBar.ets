import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { PrefsStore } from '../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../feature/player/PlayerInfoBoxStylePolicy';

/**
 * 锚定楼中楼顶部「查看更早回复」加载横条（复用于播放页、Story、动态详情、专栏详情、消息通知五端）：
 * - 仅当点击外层楼中楼摘要子回复或通知跳转落入中段/尾段且服务端游标 `hasPrev === true` 时展示；
 * - 支持浅色 / 深色 / 纯黑 OLED / Story HDS 玻璃态自适应，点击后向前无损补拉更早回复而不破坏底部续翻游标。
 */
@Component
export struct SubReplyLoadPrevBar {
  @Prop loading: boolean = false;
  @Prop idPrefix: string = 'sub';
  @Prop forceGlass: boolean = false;
  @Prop glassDark: boolean = false;
  onLoadPrev: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private accentColor(): string {
    return this.pal.accent;
  }

  private stripDividerColor(): ResourceColor {
    if (this.forceGlass) {
      return this.glassDark ? '#26FFFFFF' : '#240F172A';
    }
    return this.pal.lineSoft;
  }

  private pillBgColor(): ResourceColor {
    if (this.forceGlass) {
      return this.glassDark ? '#24FFFFFF' : '#99FFFFFF';
    }
    return this.pal.accentSoft;
  }

  private pillBorder(): BorderOptions {
    if (this.forceGlass) {
      return {
        width: 0.5,
        color: this.glassDark ? '#33FFFFFF' : '#CCFFFFFF'
      };
    }
    return { width: 0, color: Color.Transparent };
  }

  build() {
    Row() {
      Row({ space: 5 }) {
        if (this.loading) {
          LoadingProgress()
            .width(13)
            .height(13)
            .color(this.accentColor())
          Text('正在加载更早回复...')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentColor())
        } else {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(12)
            .fontColor([this.accentColor()])
          Text('查看更早的回复')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentColor())
        }
      }
      .id(this.idPrefix + '_sub_load_prev_btn')
      .accessibilityText(this.loading ? '正在加载更早回复' : '查看更早的回复')
      .width(this.isContinuous() ? '100%' : undefined)
      .height(this.isContinuous() ? 36 : 30)
      .padding({ left: 12, right: 12 })
      .borderRadius(this.isContinuous() ? 0 : Tokens.rPill)
      .backgroundColor(this.pillBgColor())
      .border(this.isContinuous()
        ? { width: { bottom: 0.5 }, color: this.stripDividerColor() }
        : this.pillBorder())
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.isContinuous() ? 0.985 : 0.94 })
      .onClick(() => {
        if (!this.loading) {
          Haptics.tap();
          this.onLoadPrev();
        }
      })
    }
    .width('100%')
    .padding(this.isContinuous() ? { top: 0, bottom: 0 } : { top: 6, bottom: 4 })
    .justifyContent(FlexAlign.Center)
  }
}
