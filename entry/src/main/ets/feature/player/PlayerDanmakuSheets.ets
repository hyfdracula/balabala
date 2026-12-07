import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DanmakuItem } from '../../common/Types';
import { DANMAKU_SEND_COLORS, DanmakuSendColor } from '../../core/danmaku/DanmakuSettingsPanel';
import { dmDotColor } from './PlayerModels';

/** 播放页发射弹幕浮层（支持直播 / 点播弹幕位置、字号、色板与快捷跳转列表/设置） */
@Component
export struct PlayerDanmakuComposeSheetView {
  @Prop isLive: boolean = false;
  @Prop danmakuOn: boolean = true;
  @Prop dmSendMode: number = 1;
  @Prop dmSendFontSize: number = 25;
  @Prop dmSendColorDec: number = 16777215;
  @Prop dmDraft: string = '';

  onOpenList: () => void = () => {};
  onOpenSettings: () => void = () => {};
  onToggleDanmaku: (on: boolean) => void = () => {};
  onSelectMode: (mode: number) => void = () => {};
  onSelectFontSize: (fs: number) => void = () => {};
  onSelectColor: (dec: number) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSend: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.isLive ? '发送直播弹幕' : '发射弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        if (!this.isLive) {
          Text('弹幕列表')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              this.onOpenList();
            })
        }
        Text('样式设置')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.onOpenSettings();
          })
        Toggle({ type: ToggleType.Switch, isOn: this.danmakuOn })
          .selectedColor(Tokens.accent)
          .onChange((on: boolean) => {
            this.onToggleDanmaku(on);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('滚动')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 1 ? Tokens.accentInk : Tokens.fg)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 1 ? Tokens.accent : Tokens.surface2)
          .onClick(() => { Haptics.tick(); this.onSelectMode(1); })
        Text('顶部')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 5 ? Tokens.accentInk : Tokens.fg)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 5 ? Tokens.accent : Tokens.surface2)
          .onClick(() => { Haptics.tick(); this.onSelectMode(5); })
        if (!this.isLive) {
          Text('底部')
            .fontSize(11.5)
            .fontWeight(this.dmSendMode === 4 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendMode === 4 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendMode === 4 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.onSelectMode(4); })
          Blank()
          Text('小字')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 18 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendFontSize === 18 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendFontSize === 18 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.onSelectFontSize(18); })
          Text('标准')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 25 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendFontSize === 25 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendFontSize === 25 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.onSelectFontSize(25); })
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(22)
              .height(22)
              .borderRadius(11)
              .backgroundColor(clr.hex)
              .border({
                width: this.dmSendColorDec === clr.dec ? 2 : 0.8,
                color: this.dmSendColorDec === clr.dec ? Tokens.accent : Tokens.line
              })
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .onClick(() => {
            Haptics.tick();
            this.onSelectColor(clr.dec);
          })
        }, (clr: DanmakuSendColor) => 'dmc_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      Row({ space: 8 }) {
        TextInput({
          text: this.dmDraft,
          placeholder: this.isLive ? '发条实时直播弹幕互动...' : '发条友善的弹幕见证当下...'
        })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => {
            this.onDraftChange(v);
          })
          .onSubmit(() => {
            this.onSend();
          })
        Text('发射')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.onSend();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }
}

/** 播放页弹幕列表浮层（支持当前附近 / 全部时间切换、关键词搜索、时间轴跳转与点赞互动） */
@Component
export struct PlayerDanmakuListSheetView {
  @Prop totalCount: number = 0;
  @Prop visibleItems: DanmakuItem[] = [];
  @Prop dmListFilter: string = 'near';
  @Prop dmListQuery: string = '';
  @Prop dmListLoading: boolean = false;
  @Prop dmLikeRev: number = 0;

  canLikeFn: (dm: DanmakuItem) => boolean = () => false;
  isLikedFn: (dm: DanmakuItem) => boolean = () => false;
  likeCountFn: (dm: DanmakuItem) => number = () => 0;

  onOpenCompose: () => void = () => {};
  onSwitchFilter: (filter: string) => void = () => {};
  onQueryChange: (q: string) => void = () => {};
  onSeekToMs: (ms: number) => void = () => {};
  onToggleLike: (dm: DanmakuItem) => void = () => {};
  onScrollRange: (start: number, end: number) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('弹幕列表')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('已加载 ' + String(this.totalCount) + ' 条 · 点按时间跳转，右侧可点赞互动')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('发弹幕')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onOpenCompose();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Row({ space: 4 }) {
          Text('当前附近')
            .fontSize(11.5)
            .fontWeight(this.dmListFilter === 'near' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'near' ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'near' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              this.onSwitchFilter('near');
            })
          Text('全部时间')
            .fontSize(11.5)
            .fontWeight(this.dmListFilter === 'all' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'all' ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'all' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              this.onSwitchFilter('all');
            })
        }

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
          TextInput({ text: this.dmListQuery, placeholder: '搜索弹幕...' })
            .layoutWeight(1)
            .height(30)
            .fontSize(12)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((v: string) => {
              this.onQueryChange(v);
            })
          if (this.dmListQuery !== '') {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(11)
              .fontColor([Tokens.dim2])
              .padding(3)
              .onClick(() => {
                this.onQueryChange('');
              })
          }
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.dmListLoading && this.totalCount === 0) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
          Text('正在加载弹幕列表...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.visibleItems.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.message')).fontSize(28).fontColor([Tokens.dim2])
          Text(this.totalCount === 0 ? '当前视频暂无已加载弹幕' : '没有匹配的弹幕内容')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.visibleItems, (dm: DanmakuItem) => {
            ListItem() {
              Row({ space: 8 }) {
                Text(Format.durationMs(dm.progressMs))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .onClick(() => {
                    this.onSeekToMs(dm.progressMs);
                  })

                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(dmDotColor(dm.colorHex))
                  .flexShrink(0)

                Text(dm.content)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .onClick(() => {
                    if (Format.copyText(dm.content)) {
                      Haptics.soft();
                      Toast.ok('已复制弹幕内容');
                    }
                  })

                if (this.canLikeFn(dm)) {
                  Row({ space: 4 }) {
                    SymbolGlyph(this.isLikedFn(dm)
                      ? $r('sys.symbol.hand_thumbsup_fill')
                      : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(13.5)
                      .fontColor([this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim])
                    if (this.likeCountFn(dm) > 0) {
                      Text(Format.count(this.likeCountFn(dm)))
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim)
                    } else {
                      Text(this.isLikedFn(dm) ? '已赞' : '赞')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim)
                    }
                  }
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.isLikedFn(dm) ? Tokens.accent : Tokens.surface2)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.onToggleLike(dm);
                  })
                }
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(VerticalAlign.Center)
            }
          }, (dm: DanmakuItem, idx: number) => dm.id + '_' + String(dm.progressMs) + '_' + String(idx) + '_' + String(this.dmLikeRev))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .onScrollIndex((start: number, end: number) => {
          this.onScrollRange(start, end);
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset + 16 })
  }
}
