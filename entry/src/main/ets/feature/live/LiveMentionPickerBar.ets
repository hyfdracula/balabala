import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { LiveReplyTarget } from '../../common/Types';

/**
 * 直播间 `@` 提及选择器（支持 `panel` 展开面板与 `inline` 输入 `@` 自动联想条两种形态）：
 * - 汇总主播、近期醒目留言用户与近期发言观众；
 * - 点按用户名直接选中为当前回复/`@` 目标，面板态右侧同步提供直达 TA 个人主页的快捷按钮；
 * - 完整适配深浅色、发弹幕光感玻璃底与竖屏/横屏/折叠紧凑布局。
 */
@Component
export struct LiveMentionPickerBar {
  @Prop candidates: LiveReplyTarget[] = [];
  @Prop activeReplyMid: number = 0;
  @Prop compact: boolean = false;
  @Prop glassActive: boolean = false;
  @Prop mode: string = 'panel'; // 'panel' | 'inline'

  onSelectMention: (target: LiveReplyTarget) => void = () => {};
  onOpenUserSpace?: (target: LiveReplyTarget) => void;
  onClose?: () => void;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  private containerBg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#590D121C' : '#96FFFFFF';
    }
    return this.pal.surface2;
  }

  private containerBorder(): BorderOptions {
    if (!this.glassActive) {
      return { width: 0.5, color: this.pal.lineSoft };
    }
    return {
      width: 0.7,
      color: this.themeDark ? '#38FFFFFF' : '#240F172A'
    };
  }

  private chipBg(selected: boolean): ResourceColor {
    if (selected) {
      return this.pal.accent;
    }
    if (this.glassActive) {
      return this.themeDark ? '#3DFFFFFF' : '#78FFFFFF';
    }
    return this.pal.surface;
  }

  private chipFg(selected: boolean): ResourceColor {
    if (selected) {
      return this.pal.accentInk;
    }
    if (this.glassActive) {
      return this.themeDark ? '#F0F3F8' : '#181B22';
    }
    return this.pal.fg;
  }

  private hintFg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#B2BCCB' : '#4E5666';
    }
    return this.pal.dim2;
  }

  private roleTagText(item: LiveReplyTarget): string {
    if (item.isAnchor === true) {
      return '主播';
    }
    if (item.isSuperChat === true) {
      return 'SC';
    }
    return '';
  }

  build() {
    if (this.mode === 'inline') {
      Row({ space: 6 }) {
        Text('@')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accent)
          .flexShrink(0)

        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.candidates, (u: LiveReplyTarget, idx: number) => {
              Row({ space: 4 }) {
                if (this.roleTagText(u) !== '') {
                  Text(this.roleTagText(u))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.activeReplyMid === u.mid ? this.pal.accentInk : this.pal.accent)
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(4)
                    .backgroundColor(this.activeReplyMid === u.mid ? '#33FFFFFF' : this.pal.accentSoft)
                    .flexShrink(0)
                }
                Text(u.uname)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.chipFg(this.activeReplyMid === u.mid))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 118 })
              }
              .id('live_mention_inline_item_' + String(idx))
              .padding({ left: 8, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.chipBg(this.activeReplyMid === u.mid))
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onSelectMention(u);
              })
            }, (u: LiveReplyTarget) => 'lmi_' + String(u.mid))
          }
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .layoutWeight(1)
      }
      .id('live_mention_inline_strip')
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.containerBg())
      .border(this.containerBorder())
      .alignItems(VerticalAlign.Center)
    } else {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text('选择要 @ 的用户')
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.chipFg(false))
          if (this.candidates.length > 0) {
            Text(String(this.candidates.length) + ' 人')
              .fontSize(10.5)
              .fontColor(this.hintFg())
          }
          Blank()
          if (this.onClose !== undefined) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(11.5)
                .fontColor([this.hintFg()])
            }
            .id('live_mention_picker_close')
            .accessibilityText('关闭用户列表')
            .width(22)
            .height(22)
            .borderRadius(11)
            .onClick(() => {
              Haptics.soft();
              if (this.onClose !== undefined) {
                this.onClose();
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.candidates.length === 0) {
          Column({ space: 4 }) {
            Text('暂无近期发言观众')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.chipFg(false))
            Text('有新弹幕出现后可在此快速 @TA，或直接点击弹幕操作')
              .fontSize(10.5)
              .fontColor(this.hintFg())
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .height(64)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.candidates, (u: LiveReplyTarget, idx: number) => {
                Row({ space: 4 }) {
                  Row({ space: 4 }) {
                    if (this.roleTagText(u) !== '') {
                      Text(this.roleTagText(u))
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.activeReplyMid === u.mid ? this.pal.accentInk : this.pal.accent)
                        .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor(this.activeReplyMid === u.mid ? '#33FFFFFF' : this.pal.accentSoft)
                        .flexShrink(0)
                    }
                    Text('@' + u.uname)
                      .fontSize(11.5)
                      .fontWeight(this.activeReplyMid === u.mid ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.chipFg(this.activeReplyMid === u.mid))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: this.compact ? 112 : 138 })
                  }
                  .id('live_mention_pick_' + String(idx))
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    Haptics.tick();
                    this.onSelectMention(u);
                  })

                  if (this.onOpenUserSpace !== undefined) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.person'))
                        .fontSize(12.5)
                        .fontColor([this.activeReplyMid === u.mid ? this.pal.accentInk : this.hintFg()])
                    }
                    .id('live_mention_space_' + String(idx))
                    .accessibilityText('查看 ' + u.uname + ' 主页')
                    .width(22)
                    .height(22)
                    .borderRadius(11)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
                    .onClick(() => {
                      Haptics.tap();
                      if (this.onOpenUserSpace !== undefined) {
                        this.onOpenUserSpace(u);
                      }
                    })
                  }
                }
                .padding({ left: 9, right: this.onOpenUserSpace !== undefined ? 4 : 9, top: 4, bottom: 4 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.chipBg(this.activeReplyMid === u.mid))
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              }, (u: LiveReplyTarget) => 'lmp_' + String(u.mid))
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: this.compact ? 94 : 124 })
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
        }
      }
      .id('live_mention_picker')
      .width('100%')
      .padding(9)
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.containerBg())
      .border(this.containerBorder())
    }
  }
}
