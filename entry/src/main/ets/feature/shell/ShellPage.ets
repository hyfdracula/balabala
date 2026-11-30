import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import { StoryRouteParam } from '../../common/Types';
import { DynamicTabPage } from '../dynamic/DynamicTabPage';
import { HomeTabPage } from '../home/HomeTabPage';
import { MineTabPage } from '../mine/MineTabPage';

/**
 * 主外壳（首页 / 动态 / 我的 + 独立悬浮圆形搜索键 + 可选 Story 竖屏连刷入口）：
 * - 支持外观设置中的：底栏宽度（自适应/标准/紧凑/迷你）、布局（居中/分开）、滚动自动隐藏；
 * - 支持「首页 Story 模式入口」与「搜索与 Story 按钮位置互换」实时切换。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('dockWidth') dockWidth: string = 'auto';
  @StorageLink('dockLayout') dockLayout: string = 'center';
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') dockHidden: boolean = false;
  @StorageLink('storyEntryOn') storyEntryOn: boolean = false;
  @StorageLink('swapSearchStoryBtn') swapSearchStoryBtn: boolean = false;

  @State private tabIdx: number = 0;
  @State private pressIdx: number = -1;
  @State private searchPress: boolean = false;
  @State private storyPress: boolean = false;

  aboutToAppear(): void {
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    if (saved !== undefined && saved >= 0 && saved <= 2) {
      this.tabIdx = saved;
    }
  }

  private switchTab(i: number): void {
    if (this.tabIdx === i) {
      Haptics.soft();
      AppStorage.setOrCreate('tabReselectTick', i + '|' + Date.now());
      return;
    }
    Haptics.tap();
    this.tabIdx = i;
    AppStorage.setOrCreate('shellTab', i);
    AppStorage.setOrCreate('dockHidden', false);
  }

  private resolvedCapsuleWidth(): number {
    if (this.dockWidth === 'standard') {
      return 248;
    }
    if (this.dockWidth === 'compact') {
      return 212;
    }
    if (this.dockWidth === 'mini') {
      return 182;
    }
    // auto: 按屏宽与是否显示 Story 按钮动态适配
    const base: number = this.storyEntryOn ? 204 : 236;
    return this.winWidthVp < 370 ? base - 16 : base;
  }

  private orbSize(): number {
    return this.dockWidth === 'mini' ? 50 : 56;
  }

  private tabSymbol(i: number, active: boolean): Resource {
    if (i === 0) {
      return active ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
    }
    if (i === 1) {
      return active ? $r('sys.symbol.bolt_fill') : $r('sys.symbol.bolt');
    }
    return active ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
  }

  private openSearch(): void {
    Haptics.tap();
    this.stack.pushPathByName('search', null);
  }

  private openStory(): void {
    Haptics.tap();
    const p: StoryRouteParam = {};
    this.stack.pushPathByName('story', p);
  }

  @Builder
  dockTabButton(i: number, label: string) {
    Column({ space: this.dockWidth === 'mini' ? 1 : 3 }) {
      SymbolGlyph(this.tabSymbol(i, this.tabIdx === i))
        .fontSize(this.dockWidth === 'mini' ? 19 : 21)
        .fontColor([this.tabIdx === i ? Tokens.accent : Tokens.dim])
      if (this.dockWidth !== 'mini') {
        Text(label)
          .fontSize(10.5)
          .fontWeight(this.tabIdx === i ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.tabIdx === i ? Tokens.accent : Tokens.dim)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .scale({
      x: this.pressIdx === i ? 0.84 : 1,
      y: this.pressIdx === i ? 0.84 : 1
    })
    .animation(Motion.flagshipSnappy())
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.pressIdx = i;
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.pressIdx = -1;
      }
    })
    .onClick(() => {
      this.switchTab(i);
    })
  }

  @Builder
  searchOrb() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(21)
        .fontColor([Tokens.fg])
    }
    .width(this.orbSize())
    .height(this.orbSize())
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
    .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
    .border(Mat.glassRimBorder(this.hdsOn))
    .shadow(Mat.glassFloatShadow(this.hdsOn))
    .scale({ x: this.searchPress ? 0.86 : 1, y: this.searchPress ? 0.86 : 1 })
    .animation(Motion.flagshipSnappy())
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.searchPress = true;
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.searchPress = false;
      }
    })
    .onClick(() => {
      this.openSearch();
    })
  }

  @Builder
  storyOrb() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.play_circle_fill'))
        .fontSize(22)
        .fontColor([Tokens.accent])
    }
    .width(this.orbSize())
    .height(this.orbSize())
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
    .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
    .border(Mat.glassRimBorder(this.hdsOn))
    .shadow(Mat.glassFloatShadow(this.hdsOn))
    .scale({ x: this.storyPress ? 0.86 : 1, y: this.storyPress ? 0.86 : 1 })
    .animation(Motion.flagshipSnappy())
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.storyPress = true;
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.storyPress = false;
      }
    })
    .onClick(() => {
      this.openStory();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 主内容区（三页签保活切换）
      Stack() {
        Column() {
          HomeTabPage()
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 0 ? Visibility.Visible : Visibility.None)

        Column() {
          DynamicTabPage()
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 1 ? Visibility.Visible : Visibility.None)

        Column() {
          MineTabPage()
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 2 ? Visibility.Visible : Visibility.None)
      }
      .width('100%')
      .height('100%')

      // 底部悬浮液态玻璃胶囊 + 搜索 / Story 快捷圆钮
      Row({ space: 10 }) {
        // 开启 Story 且未互换时，搜索居右、Story 紧邻（互换则相反）
        if (this.storyEntryOn && this.dockLayout === 'center' && this.swapSearchStoryBtn) {
          this.searchOrb()
        }

        Row() {
          this.dockTabButton(0, '首页')
          this.dockTabButton(1, '动态')
          this.dockTabButton(2, '我的')
        }
        .width(this.resolvedCapsuleWidth())
        .height(this.orbSize())
        .padding({ left: 8, right: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
        .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
        .border(Mat.glassRimBorder(this.hdsOn))
        .shadow(Mat.glassFloatShadow(this.hdsOn))

        if (this.dockLayout === 'split') {
          Blank()
        }

        if (this.storyEntryOn) {
          if (this.swapSearchStoryBtn) {
            if (this.dockLayout === 'split') {
              this.searchOrb()
            }
            this.storyOrb()
          } else {
            this.storyOrb()
            this.searchOrb()
          }
        } else {
          this.searchOrb()
        }
      }
      .width(this.dockLayout === 'split' ? '100%' : undefined)
      .padding(this.dockLayout === 'split' ? { left: Tokens.pagePad, right: Tokens.pagePad } : 0)
      .margin({ bottom: this.bottomInset + 10 })
      .alignItems(VerticalAlign.Center)
      .translate({ y: (this.dockAutoHide && this.dockHidden) ? 110 : 0 })
      .opacity((this.dockAutoHide && this.dockHidden) ? 0 : 1)
      .animation(Motion.flagshipSpring())
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
  }
}
