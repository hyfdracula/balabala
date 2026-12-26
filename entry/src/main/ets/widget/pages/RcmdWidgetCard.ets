const rcmdWidgetStorage: LocalStorage = new LocalStorage();

/**
 * BalaBala 桌面小卡片（哔哩推荐）：
 * - 原生适配 2*2（全出血封面单卡）/ 2*4（16:10 封面 + 标题 + 快捷胶囊）/ 4*4（三连精选列表 + 快捷底栏）；
 * - 全部动态状态均通过零参 @Builder 直读 this.xxx @LocalStorageProp，彻底规避 ArkUI V1 多参 @Builder 按值拷贝不刷新坑；
 * - 纯声明式 Form-safe ArkUI 组件，自动跟随系统深浅色资源，零违规导入；
 * - 点击视频直达播放页，点击快捷入口直达搜索/动态/稍后再看/历史，点击「换一换」原地切换下一条。
 */
@Entry(rcmdWidgetStorage)
@Component
struct RcmdWidgetCard {
  @LocalStorageProp('dimension') dimension: string = '2*4';
  @LocalStorageProp('hasData') hasData: boolean = false;
  @LocalStorageProp('refreshing') refreshing: boolean = false;
  @LocalStorageProp('updatedText') updatedText: string = '';
  @LocalStorageProp('sourceLabel') sourceLabel: string = '精选推荐';

  @LocalStorageProp('v0Title') v0Title: string = '点击探索 B 站精选推荐视频';
  @LocalStorageProp('v0Up') v0Up: string = 'BalaBala';
  @LocalStorageProp('v0View') v0View: string = '';
  @LocalStorageProp('v0Dur') v0Dur: string = '';
  @LocalStorageProp('v0Bvid') v0Bvid: string = '';
  @LocalStorageProp('v0Aid') v0Aid: number = 0;
  @LocalStorageProp('v0Cid') v0Cid: number = 0;
  @LocalStorageProp('v0CoverKey') v0CoverKey: string = '';
  @LocalStorageProp('v0HasCover') v0HasCover: boolean = false;

  @LocalStorageProp('v1Title') v1Title: string = '';
  @LocalStorageProp('v1Up') v1Up: string = '';
  @LocalStorageProp('v1View') v1View: string = '';
  @LocalStorageProp('v1Dur') v1Dur: string = '';
  @LocalStorageProp('v1Bvid') v1Bvid: string = '';
  @LocalStorageProp('v1Aid') v1Aid: number = 0;
  @LocalStorageProp('v1Cid') v1Cid: number = 0;
  @LocalStorageProp('v1CoverKey') v1CoverKey: string = '';
  @LocalStorageProp('v1HasCover') v1HasCover: boolean = false;

  @LocalStorageProp('v2Title') v2Title: string = '';
  @LocalStorageProp('v2Up') v2Up: string = '';
  @LocalStorageProp('v2View') v2View: string = '';
  @LocalStorageProp('v2Dur') v2Dur: string = '';
  @LocalStorageProp('v2Bvid') v2Bvid: string = '';
  @LocalStorageProp('v2Aid') v2Aid: number = 0;
  @LocalStorageProp('v2Cid') v2Cid: number = 0;
  @LocalStorageProp('v2CoverKey') v2CoverKey: string = '';
  @LocalStorageProp('v2HasCover') v2HasCover: boolean = false;

  private openVideo(bvid: string, aid: number, cid: number, title: string, ownerName: string): void {
    if (bvid === '') {
      this.openAction('tab_home');
      return;
    }
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        widgetAction: 'video',
        bvid: bvid,
        aid: aid,
        cid: cid,
        title: title,
        ownerName: ownerName
      }
    });
  }

  private openAction(widgetAction: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        widgetAction: widgetAction
      }
    });
  }

  private triggerNext(): void {
    postCardAction(this, {
      action: 'message',
      params: {
        widgetEvent: 'next_rcmd'
      }
    });
  }

  private metaLine(up: string, view: string): string {
    if (up !== '' && view !== '') {
      return up + ' · ' + view;
    }
    return up !== '' ? up : view;
  }

  @Builder
  build2x2() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.v0HasCover && this.v0CoverKey !== '') {
        Image('memory://' + this.v0CoverKey)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Image($r('app.media.icon_tv_pink'))
            .width(44)
            .height(44)
            .borderRadius(12)
            .opacity(0.92)
        }
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 145,
          colors: [
            ['#2B1C24', 0.0],
            ['#181A22', 1.0]
          ]
        })
      }

      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [
            ['#73000000', 0.0],
            ['#14000000', 0.34],
            ['#40000000', 0.56],
            ['#DE000000', 1.0]
          ]
        })

      Column() {
        Row() {
          Row({ space: 4 }) {
            Image($r('app.media.icon_tv_pink'))
              .width(14)
              .height(14)
              .borderRadius(4)
            Text(this.sourceLabel !== '' ? this.sourceLabel : '哔哩推荐')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
          }
          .padding({ left: 6, right: 7, top: 3, bottom: 3 })
          .borderRadius(10)
          .backgroundColor('#66000000')

          Blank()

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(13)
              .fontColor(['#FFFFFF'])
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .backgroundColor('#66000000')
          .onClick(() => {
            this.triggerNext();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Blank()

        Column({ space: 3 }) {
          Text(this.hasData && this.v0Title !== '' ? this.v0Title : '点击打开 BalaBala 看推荐')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .lineHeight(16.5)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Row({ space: 4 }) {
            Text(this.hasData ? this.metaLine(this.v0Up, this.v0View) : '点右上角刷新推荐')
              .fontSize(10)
              .fontColor('#D9FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.v0Dur !== '') {
              Text(this.v0Dur)
                .fontSize(9.5)
                .fontColor('#CCFFFFFF')
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .padding(10)
    }
    .width('100%')
    .height('100%')
    .onClick(() => {
      this.openVideo(this.v0Bvid, this.v0Aid, this.v0Cid, this.v0Title, this.v0Up);
    })
  }

  @Builder
  build2x4() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Row({ space: 6 }) {
          Image($r('app.media.icon_tv_pink'))
            .width(18)
            .height(18)
            .borderRadius(5)
          Text('哔哩推荐')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_fg'))
            .maxLines(1)
          Text(this.sourceLabel !== '' ? this.sourceLabel : '精选')
            .fontSize(9.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_accent'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(8)
            .backgroundColor($r('app.color.widget_accent_soft'))
        }
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openAction('tab_home');
        })

        Blank()

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_fg')])
          Text('搜索')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_fg'))
        }
        .height(24)
        .padding({ left: 8, right: 8 })
        .borderRadius(12)
        .backgroundColor($r('app.color.widget_surface'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openAction('search');
        })

        Row({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(11.5)
            .fontColor([$r('app.color.widget_accent')])
          Text(this.refreshing ? '刷新中' : '换一换')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_accent'))
        }
        .height(24)
        .padding({ left: 8, right: 8 })
        .borderRadius(12)
        .backgroundColor($r('app.color.widget_accent_soft'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.triggerNext();
        })
      }
      .width('100%')
      .height(24)
      .alignItems(VerticalAlign.Center)

      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          if (this.v0HasCover && this.v0CoverKey !== '') {
            Image('memory://' + this.v0CoverKey)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              Image($r('app.media.icon_tv_pink'))
                .width(28)
                .height(28)
                .borderRadius(7)
                .opacity(0.88)
            }
            .width('100%')
            .height('100%')
            .backgroundColor($r('app.color.widget_cover_placeholder'))
          }

          if (this.v0Dur !== '') {
            Text(this.v0Dur)
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .margin({ right: 5, bottom: 5 })
              .borderRadius(5)
              .backgroundColor('#99000000')
          }
        }
        .borderRadius(10)
        .clip(true)
        .height('100%')
        .aspectRatio(1.6)
        .onClick(() => {
          this.openVideo(this.v0Bvid, this.v0Aid, this.v0Cid, this.v0Title, this.v0Up);
        })

        Column() {
          Column({ space: 4 }) {
            Text(this.hasData && this.v0Title !== '' ? this.v0Title : '打开 BalaBala 或点「换一换」获取推荐视频')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.widget_fg'))
              .lineHeight(17.5)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.person'))
                .fontSize(10.5)
                .fontColor([$r('app.color.widget_dim')])
              Text(this.hasData ? this.metaLine(this.v0Up, this.v0View) : '等待刷新内容')
                .fontSize(10.5)
                .fontColor($r('app.color.widget_dim'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .onClick(() => {
            this.openVideo(this.v0Bvid, this.v0Aid, this.v0Cid, this.v0Title, this.v0Up);
          })

          Blank()

          Row({ space: 5 }) {
            Text('动态')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.widget_fg'))
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .layoutWeight(1)
              .height(22)
              .borderRadius(8)
              .backgroundColor($r('app.color.widget_surface'))
              .onClick(() => {
                this.openAction('tab_dynamic');
              })

            Text('稍后再看')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.widget_fg'))
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .layoutWeight(1.35)
              .height(22)
              .borderRadius(8)
              .backgroundColor($r('app.color.widget_surface'))
              .onClick(() => {
                this.openAction('watch_later');
              })

            Text('历史')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.widget_fg'))
              .textAlign(TextAlign.Center)
              .maxLines(1)
              .layoutWeight(1)
              .height(22)
              .borderRadius(8)
              .backgroundColor($r('app.color.widget_surface'))
              .onClick(() => {
                this.openAction('history');
              })
          }
          .width('100%')
        }
        .layoutWeight(1)
        .height('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.widget_bg'))
  }

  @Builder
  videoRowV0() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.v0HasCover && this.v0CoverKey !== '') {
          Image('memory://' + this.v0CoverKey)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.icon_tv_pink'))
              .width(24)
              .height(24)
              .borderRadius(6)
              .opacity(0.88)
          }
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.widget_cover_placeholder'))
        }
        if (this.v0Dur !== '') {
          Text(this.v0Dur)
            .fontSize(9)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
            .margin({ right: 4, bottom: 4 })
            .borderRadius(4)
            .backgroundColor('#99000000')
        }
      }
      .borderRadius(8)
      .clip(true)
      .height('100%')
      .constraintSize({ maxHeight: 68 })
      .aspectRatio(1.6)

      Column({ space: 4 }) {
        Text(this.hasData && this.v0Title !== '' ? this.v0Title : '打开 BalaBala 或点右上角「换一换」获取推荐')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_fg'))
          .lineHeight(17)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.person'))
            .fontSize(10)
            .fontColor([$r('app.color.widget_dim')])
          Text(this.hasData ? this.metaLine(this.v0Up, this.v0View) : 'BalaBala')
            .fontSize(10.5)
            .fontColor($r('app.color.widget_dim'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ top: 3, bottom: 3 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openVideo(this.v0Bvid, this.v0Aid, this.v0Cid, this.v0Title, this.v0Up);
    })
  }

  @Builder
  videoRowV1() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.v1HasCover && this.v1CoverKey !== '') {
          Image('memory://' + this.v1CoverKey)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.icon_tv_pink'))
              .width(24)
              .height(24)
              .borderRadius(6)
              .opacity(0.88)
          }
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.widget_cover_placeholder'))
        }
        if (this.v1Dur !== '') {
          Text(this.v1Dur)
            .fontSize(9)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
            .margin({ right: 4, bottom: 4 })
            .borderRadius(4)
            .backgroundColor('#99000000')
        }
      }
      .borderRadius(8)
      .clip(true)
      .height('100%')
      .constraintSize({ maxHeight: 68 })
      .aspectRatio(1.6)

      Column({ space: 4 }) {
        Text(this.v1Title !== '' ? this.v1Title : '更多热门视频等待刷新')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_fg'))
          .lineHeight(17)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.person'))
            .fontSize(10)
            .fontColor([$r('app.color.widget_dim')])
          Text(this.metaLine(this.v1Up, this.v1View))
            .fontSize(10.5)
            .fontColor($r('app.color.widget_dim'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ top: 3, bottom: 3 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openVideo(this.v1Bvid, this.v1Aid, this.v1Cid, this.v1Title, this.v1Up);
    })
  }

  @Builder
  videoRowV2() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.v2HasCover && this.v2CoverKey !== '') {
          Image('memory://' + this.v2CoverKey)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.icon_tv_pink'))
              .width(24)
              .height(24)
              .borderRadius(6)
              .opacity(0.88)
          }
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.widget_cover_placeholder'))
        }
        if (this.v2Dur !== '') {
          Text(this.v2Dur)
            .fontSize(9)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
            .margin({ right: 4, bottom: 4 })
            .borderRadius(4)
            .backgroundColor('#99000000')
        }
      }
      .borderRadius(8)
      .clip(true)
      .height('100%')
      .constraintSize({ maxHeight: 68 })
      .aspectRatio(1.6)

      Column({ space: 4 }) {
        Text(this.v2Title !== '' ? this.v2Title : '支持点按直达播放器观看')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_fg'))
          .lineHeight(17)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.person'))
            .fontSize(10)
            .fontColor([$r('app.color.widget_dim')])
          Text(this.metaLine(this.v2Up, this.v2View))
            .fontSize(10.5)
            .fontColor($r('app.color.widget_dim'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ top: 3, bottom: 3 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openVideo(this.v2Bvid, this.v2Aid, this.v2Cid, this.v2Title, this.v2Up);
    })
  }

  @Builder
  build4x4() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Row({ space: 6 }) {
          Image($r('app.media.icon_tv_pink'))
            .width(18)
            .height(18)
            .borderRadius(5)
          Text('哔哩推荐')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_fg'))
          Text(this.sourceLabel !== '' ? this.sourceLabel : '精选')
            .fontSize(9.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_accent'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(8)
            .backgroundColor($r('app.color.widget_accent_soft'))
          if (this.updatedText !== '') {
            Text(this.updatedText)
              .fontSize(10)
              .fontColor($r('app.color.widget_dim'))
          }
        }
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openAction('tab_home');
        })

        Blank()

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_accent')])
          Text(this.refreshing ? '刷新中' : '换一换')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_accent'))
        }
        .height(26)
        .padding({ left: 10, right: 10 })
        .borderRadius(13)
        .backgroundColor($r('app.color.widget_accent_soft'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.triggerNext();
        })
      }
      .width('100%')
      .height(26)
      .alignItems(VerticalAlign.Center)

      Column({ space: 4 }) {
        this.videoRowV0()
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.widget_divider'))
        this.videoRowV1()
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.widget_divider'))
        this.videoRowV2()
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_accent')])
          Text('搜索')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_fg'))
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.widget_surface'))
        .onClick(() => {
          this.openAction('search');
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_accent')])
          Text('动态')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_fg'))
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.widget_surface'))
        .onClick(() => {
          this.openAction('tab_dynamic');
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.play_square'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_accent')])
          Text('稍后再看')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_fg'))
        }
        .layoutWeight(1.2)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.widget_surface'))
        .onClick(() => {
          this.openAction('watch_later');
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(12)
            .fontColor([$r('app.color.widget_accent')])
          Text('历史')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.widget_fg'))
        }
        .layoutWeight(1)
        .height(30)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(10)
        .backgroundColor($r('app.color.widget_surface'))
        .onClick(() => {
          this.openAction('history');
        })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.widget_bg'))
  }

  build() {
    Stack() {
      if (this.dimension === '2*2') {
        this.build2x2()
      } else if (this.dimension === '4*4') {
        this.build4x4()
      } else {
        this.build2x4()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.widget_bg'))
  }
}
