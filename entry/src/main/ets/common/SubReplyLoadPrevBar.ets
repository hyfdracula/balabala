import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { Tokens } from './Tokens';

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
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;

  private accentColor(): string {
    const _d: boolean = this.themeDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d) {
      return Tokens.accent;
    }
    return Tokens.accent;
  }

  private pillBgColor(): ResourceColor {
    const _d: boolean = this.themeDark;
    if (this.forceGlass) {
      return this.glassDark ? '#24FFFFFF' : '#99FFFFFF';
    }
    return _d ? Tokens.accentSoft : Tokens.accentSoft;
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
      .height(30)
      .padding({ left: 12, right: 12 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pillBgColor())
      .border(this.pillBorder())
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        if (!this.loading) {
          Haptics.tap();
          this.onLoadPrev();
        }
      })
    }
    .width('100%')
    .padding({ top: 6, bottom: 4 })
    .justifyContent(FlexAlign.Center)
  }
}
