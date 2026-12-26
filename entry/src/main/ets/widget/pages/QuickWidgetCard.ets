const quickWidgetStorage: LocalStorage = new LocalStorage();

/**
 * BalaBala 桌面小卡片（快捷直达 · 热搜与工具）：
 * - 原生适配 2*2（搜索胶囊 + 四宫格快捷入口）与 2*4（搜索栏 + 实时 B 站热搜词条 + 四快捷入口）；
 * - 全部动态热搜词条均通过零参 @Builder 直读 this.xxx @LocalStorageProp，杜绝按值拷贝不刷新；
 * - 点击搜索或任意热搜词条直达搜索页并自动发起搜索，点击快捷入口直达动态/稍后再看/历史/收藏；
 * - 全量使用 Form-safe 组件与深浅色系统资源，离线场景亦保持完整可用。
 */
@Entry(quickWidgetStorage)
@Component
struct QuickWidgetCard {
  @LocalStorageProp('dimension') dimension: string = '2*4';
  @LocalStorageProp('hasHot') hasHot: boolean = false;
  @LocalStorageProp('refreshing') refreshing: boolean = false;
  @LocalStorageProp('updatedText') updatedText: string = '';

  @LocalStorageProp('h0Keyword') h0Keyword: string = '';
  @LocalStorageProp('h0Show') h0Show: string = '';
  @LocalStorageProp('h0Badge') h0Badge: string = '';

  @LocalStorageProp('h1Keyword') h1Keyword: string = '';
  @LocalStorageProp('h1Show') h1Show: string = '';
  @LocalStorageProp('h1Badge') h1Badge: string = '';

  private openAction(widgetAction: string, keyword: string = ''): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        widgetAction: widgetAction,
        keyword: keyword
      }
    });
  }

  private refreshHot(): void {
    postCardAction(this, {
      action: 'message',
      params: {
        widgetEvent: 'refresh_hot'
      }
    });
  }

  @Builder
  staticTile(icon: Resource, label: string, action: string) {
    Column({ space: 4 }) {
      SymbolGlyph(icon)
        .fontSize(17)
        .fontColor([$r('app.color.widget_accent')])
      Text(label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.widget_fg'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(12)
    .backgroundColor($r('app.color.widget_surface'))
    .onClick(() => {
      this.openAction(action);
    })
  }

  @Builder
  build2x2() {
    Column({ space: 7 }) {
      Row({ space: 6 }) {
        Image($r('app.media.icon_tv_pink'))
          .width(16)
          .height(16)
          .borderRadius(4)
        Text('搜视频 / UP')
          .fontSize(11.5)
          .fontColor($r('app.color.widget_dim'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(13)
          .fontColor([$r('app.color.widget_accent')])
      }
      .width('100%')
      .height(30)
      .padding({ left: 9, right: 9 })
      .borderRadius(15)
      .backgroundColor($r('app.color.widget_surface'))
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.openAction('search');
      })

      Column({ space: 6 }) {
        Row({ space: 6 }) {
          this.staticTile($r('sys.symbol.bolt_fill'), '动态', 'tab_dynamic')
          this.staticTile($r('sys.symbol.play_square'), '稍后再看', 'watch_later')
        }
        .width('100%')
        .layoutWeight(1)

        Row({ space: 6 }) {
          this.staticTile($r('sys.symbol.clock'), '历史', 'history')
          this.staticTile($r('sys.symbol.star_fill'), '收藏', 'favorites')
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding(10)
    .backgroundColor($r('app.color.widget_bg'))
  }

  @Builder
  hotChip0() {
    Row({ space: 5 }) {
      if (this.hasHot && this.h0Badge !== '') {
        Text(this.h0Badge)
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 })
          .borderRadius(5)
          .backgroundColor($r('app.color.widget_accent'))
      } else {
        SymbolGlyph($r('sys.symbol.flame_fill'))
          .fontSize(11.5)
          .fontColor([$r('app.color.widget_accent')])
      }
      Text(this.hasHot && this.h0Show !== '' ? this.h0Show : (this.refreshing ? '正在刷新热搜...' : '发现今日热门'))
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.widget_fg'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .layoutWeight(1)
    .height(30)
    .padding({ left: 9, right: 9 })
    .borderRadius(10)
    .backgroundColor($r('app.color.widget_surface_chip'))
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openAction('search', this.hasHot ? this.h0Keyword : '');
    })
  }

  @Builder
  hotChip1() {
    Row({ space: 5 }) {
      if (this.hasHot && this.h1Badge !== '') {
        Text(this.h1Badge)
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 })
          .borderRadius(5)
          .backgroundColor($r('app.color.widget_accent'))
      } else {
        SymbolGlyph($r('sys.symbol.flame_fill'))
          .fontSize(11.5)
          .fontColor([$r('app.color.widget_accent')])
      }
      Text(this.hasHot && this.h1Show !== '' ? this.h1Show : '搜索想看的内容')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.widget_fg'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .layoutWeight(1)
    .height(30)
    .padding({ left: 9, right: 9 })
    .borderRadius(10)
    .backgroundColor($r('app.color.widget_surface_chip'))
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openAction('search', this.hasHot ? this.h1Keyword : '');
    })
  }

  @Builder
  build2x4() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 7 }) {
          Image($r('app.media.icon_tv_pink'))
            .width(18)
            .height(18)
            .borderRadius(5)
          Text('搜索 B 站视频、番剧、UP 主...')
            .fontSize(12)
            .fontColor($r('app.color.widget_dim'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(14)
            .fontColor([$r('app.color.widget_accent')])
        }
        .layoutWeight(1)
        .height(32)
        .padding({ left: 10, right: 11 })
        .borderRadius(16)
        .backgroundColor($r('app.color.widget_surface'))
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openAction('search');
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(14)
            .fontColor([$r('app.color.widget_accent')])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor($r('app.color.widget_accent_soft'))
        .onClick(() => {
          this.refreshHot();
        })
      }
      .width('100%')
      .height(32)
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        this.hotChip0()
        this.hotChip1()
      }
      .width('100%')

      Row({ space: 7 }) {
        this.staticTile($r('sys.symbol.bolt_fill'), '动态', 'tab_dynamic')
        this.staticTile($r('sys.symbol.play_square'), '稍后再看', 'watch_later')
        this.staticTile($r('sys.symbol.clock'), '历史记录', 'history')
        this.staticTile($r('sys.symbol.star_fill'), '我的收藏', 'favorites')
      }
      .width('100%')
      .layoutWeight(1)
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
      } else {
        this.build2x4()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.widget_bg'))
  }
}
