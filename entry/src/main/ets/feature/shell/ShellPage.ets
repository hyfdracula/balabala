import { CommonModifier } from '@kit.ArkUI';
import { BREAKPOINT_SM_END, isCompactWidth, resolvePagePad } from '../../common/Adaptive';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { DOCK_GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SmartGrip } from '../../common/SmartGrip';
import { Tokens } from '../../common/Tokens';
import { StoryRouteParam } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { DynamicTabPage } from '../dynamic/DynamicTabPage';
import { HomeTabPage } from '../home/HomeTabPage';
import { ListenTabPage } from '../listen/ListenTabPage';
import { MineTabPage } from '../mine/MineTabPage';
import { setDockHidden, setTopBarHidden } from './ShellTopBar';

/**
 * 主外壳（首页 / 动态 / 我的 + 独立悬浮圆形搜索键 + 可选 Story 竖屏连刷入口）：
 * - 页签图标使用原生 ReplaceSymbolEffect 矢量形变，拒绝双重按压过缩；
 * - 底部悬浮胶囊与圆钮采用方向感知 one-by-one 弹簧依次跟随（收起时右侧圆钮先行退场、弹出时主胶囊率先归位）；
 * - 悬浮层统一使用 Rosen GPU .backgroundEffect，完整兼容沉浸光感与经典实色双皮肤。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') dockGlassStrength: number = DOCK_GLASS_STRENGTH_DEFAULT;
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
  @StorageLink('listenEntryOn') @Watch('onListenEntryChanged') listenEntryOn: boolean = true;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';

  @StorageLink('shellTab') @Watch('onExternalShellTab') externalShellTab: number = -1;

  @State private tabIdx: number = 0;
  @State private tabSwitchTick: number = -1;
  private readonly searchOrbNodeId: string = HeroTransition.allocId('search_orb');
  private readonly storyOrbNodeId: string = HeroTransition.allocId('story_orb');
  private readonly capsuleBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly searchBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly storyBarModifier: CommonModifier = new CommonModifier().clip(false);
  private deferredPushTimer: number = -1;

  aboutToDisappear(): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
  }

  aboutToAppear(): void {
    AudioPlayerManager.shared().initFromStorage();
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    const maxTab: number = this.listenEntryOn ? 3 : 2;
    if (saved !== undefined && saved >= 0 && saved <= maxTab) {
      this.tabIdx = saved;
    } else {
      const defTabRaw: number = Math.max(0, Math.min(maxTab, PrefsStore.settings().defaultStartTab));
      const defTab: number = (defTabRaw === 3 && !this.listenEntryOn) ? 0 : defTabRaw;
      this.tabIdx = defTab;
      AppStorage.setOrCreate('shellTab', defTab);
    }
  }

  private onListenEntryChanged(): void {
    if (!this.listenEntryOn && this.tabIdx === 3) {
      this.tabIdx = 0;
      AppStorage.setOrCreate('shellTab', 0);
      setDockHidden(false);
      setTopBarHidden(false);
    }
  }

  private onExternalShellTab(): void {
    const maxTab: number = this.listenEntryOn ? 3 : 2;
    if (this.externalShellTab >= 0 && this.externalShellTab <= maxTab && this.externalShellTab !== this.tabIdx) {
      this.tabIdx = this.externalShellTab;
      setDockHidden(false);
      setTopBarHidden(false);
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
    this.tabSwitchTick = this.tabSwitchTick < 0 ? 1 : (this.tabSwitchTick + 1);
    AppStorage.setOrCreate('shellTab', i);
    setDockHidden(false);
    setTopBarHidden(false);
  }

  private isCompactViewport(): boolean {
    return isCompactWidth(this.winWidthVp) || (this.winHeightVp > 100 && this.winHeightVp < 460);
  }

  private dockGap(): number {
    return this.isCompactViewport() ? 8 : 10;
  }

  private dockBottomMargin(): number {
    return this.isCompactViewport() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 10);
  }

  private resolvedCapsuleWidth(): number {
    const fourTabs: boolean = this.listenEntryOn;
    let desired: number;
    if (this.dockWidth === 'standard') {
      desired = fourTabs ? 276 : 248;
    } else if (this.dockWidth === 'compact') {
      desired = fourTabs ? 240 : 212;
    } else if (this.dockWidth === 'mini') {
      desired = fourTabs ? 212 : 182;
    } else {
      const base: number = fourTabs
        ? (this.storyEntryOn ? 236 : 268)
        : (this.storyEntryOn ? 204 : 236);
      if (this.winWidthVp >= BREAKPOINT_SM_END) {
        desired = fourTabs
          ? (this.storyEntryOn ? 260 : 292)
          : (this.storyEntryOn ? 220 : 256);
      } else {
        desired = this.winWidthVp < 370 ? base - 16 : base;
      }
    }
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
    const sidePad: number = this.dockLayout === 'split' ? resolvePagePad(winW) : 12;
    const orbCount: number = this.storyEntryOn ? 2 : 1;
    const maxAvail: number = Math.max(150, Math.floor(winW - sidePad * 2 - orbCount * this.orbSize() - orbCount * this.dockGap()));
    return Math.min(desired, maxAvail);
  }

  private orbSize(): number {
    return (this.dockWidth === 'mini' || this.isCompactViewport()) ? 50 : 58;
  }

  private tabSymbol(i: number, active: boolean): Resource {
    if (i === 0) {
      return active ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
    }
    if (i === 1) {
      return active ? $r('sys.symbol.bolt_fill') : $r('sys.symbol.bolt');
    }
    if (i === 3) {
      return active ? $r('sys.symbol.headphones_fill') : $r('sys.symbol.headphones');
    }
    return active ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
  }

  private pushAfterCleanNav(route: string, param: Object | null): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    const flushed: boolean = HeroTransition.flushActiveNavTransition();
    if (flushed) {
      this.deferredPushTimer = setTimeout(() => {
        this.deferredPushTimer = -1;
        this.stack.pushPathByName(route, param);
      }, 24);
    } else {
      this.stack.pushPathByName(route, param);
    }
  }

  private openSearch(): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'search') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForSearch(this.getUIContext(), this.searchOrbNodeId, this.orbSize() / 2);
    } else {
      HeroTransition.clearPendingSearchSource();
    }
    this.pushAfterCleanNav('search', null);
  }

  private openStory(): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'story') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForStory(this.getUIContext(), this.storyOrbNodeId, this.orbSize() / 2);
    } else {
      HeroTransition.clearPendingStorySource();
    }
    const p: StoryRouteParam = {};
    this.pushAfterCleanNav('story', p);
  }

  private isDockCollapsed(): boolean {
    return (this.tabIdx === 0 || this.tabIdx === 1 || this.tabIdx === 3) && this.dockAutoHide && this.dockHidden;
  }

  /** 方向感知阶梯延时：隐藏时右侧圆钮先退（0->1->2），恢复时左侧胶囊先回（2->1->0） */
  private dockPartAnim(orderFromLeft: number): AnimateParam {
    const hiding: boolean = this.isDockCollapsed();
    const rank: number = hiding ? (2 - orderFromLeft) : orderFromLeft;
    return Motion.oneByOneAnim(rank, this.motionMode, 34, 8);
  }

  @Builder
  dockTabButton(i: number, label: string) {
    Column({ space: (this.dockWidth === 'mini' || this.isCompactViewport()) ? 1 : 3 }) {
      SymbolGlyph(this.tabSymbol(i, this.tabIdx === i))
        .fontSize((this.dockWidth === 'mini' || this.isCompactViewport()) ? 19 : 21)
        .maxFontScale(1.15)
        .fontColor([this.tabIdx === i
          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          : Mat.dockTabIcon(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength)])
        .symbolEffect(Motion.replaceEffect(), this.tabSwitchTick)
      if (this.dockWidth !== 'mini') {
        Text(label)
          .fontSize(this.isCompactViewport() ? 9.5 : 10.5)
          .maxFontScale(1.15)
          .fontWeight(this.tabIdx === i ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.tabIdx === i
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.dockTabFg(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength))
      }
    }
    .layoutWeight(1)
    .height('100%')
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.tabIdx === i
      ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
      : Color.Transparent)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.switchTab(i);
    })
  }

  @Builder
  dockMainCapsuleBar() {
    Row() {
      this.dockTabButton(0, '首页')
      this.dockTabButton(1, '动态')
      if (this.listenEntryOn) {
        this.dockTabButton(3, '听')
      }
      this.dockTabButton(2, '我的')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 5, right: 5, top: 4, bottom: 4 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
  }

  /** 紧贴主导航胶囊尺寸的横向 Tabs BarPosition.End 承载宿主：保留原生 ImmersiveMaterial 作用域且热区严格限定于胶囊自身 */
  @Builder
  dockMainCapsule(orderFromLeft: number) {
    Tabs({ barPosition: BarPosition.End, barModifier: this.capsuleBarModifier }) {
      TabContent() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)
      }
      .tabBar(this.dockMainCapsuleBar())
    }
    .vertical(false)
    .scrollable(false)
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .barWidth('100%')
    .barHeight('100%')
    .divider(null)
    .width(this.resolvedCapsuleWidth())
    .height(this.orbSize())
    .clip(false)
    .expandSafeArea([], [])
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
    .animation(this.windowRotating ? null : this.dockPartAnim(orderFromLeft))
  }

  @Builder
  searchOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(21)
        .maxFontScale(1.15)
        .fontColor([Mat.dockIcon(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength)])
    }
    .id(this.searchOrbNodeId)
    .width('100%')
    .height('100%')
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.openSearch();
    })
  }

  @Builder
  searchOrb(orderFromLeft: number) {
    Tabs({ barPosition: BarPosition.End, barModifier: this.searchBarModifier }) {
      TabContent() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)
      }
      .tabBar(this.searchOrbBar())
    }
    .vertical(false)
    .scrollable(false)
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .barWidth('100%')
    .barHeight('100%')
    .divider(null)
    .width(this.orbSize())
    .height(this.orbSize())
    .clip(false)
    .expandSafeArea([], [])
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
    .animation(this.windowRotating ? null : this.dockPartAnim(orderFromLeft))
  }

  @Builder
  storyOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.play_circle_fill'))
        .fontSize(22)
        .maxFontScale(1.15)
        .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
    }
    .id(this.storyOrbNodeId)
    .width('100%')
    .height('100%')
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.openStory();
    })
  }

  @Builder
  storyOrb(orderFromLeft: number) {
    Tabs({ barPosition: BarPosition.End, barModifier: this.storyBarModifier }) {
      TabContent() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)
      }
      .tabBar(this.storyOrbBar())
    }
    .vertical(false)
    .scrollable(false)
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .barWidth('100%')
    .barHeight('100%')
    .divider(null)
    .width(this.orbSize())
    .height(this.orbSize())
    .clip(false)
    .expandSafeArea([], [])
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
    .animation(this.windowRotating ? null : this.dockPartAnim(orderFromLeft))
  }

  /** 底部悬浮液态玻璃导航栏浮岛行：各浮岛各自独立挂紧贴尺寸的横向 Tabs，空白边距/上下留白/浮岛间隙及自动隐藏态 100% 透传底层滑动 */
  @Builder
  floatingDockBar() {
    Row({ space: this.dockGap() }) {
      if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
        // 左手握持：搜索 / Story 快捷圆钮自动切换至左侧大拇指可达区
        if (this.storyEntryOn) {
          if (this.swapSearchStoryBtn) {
            this.storyOrb(0)
            this.searchOrb(1)
          } else {
            this.searchOrb(0)
            this.storyOrb(1)
          }
        } else {
          this.searchOrb(0)
        }

        if (this.dockLayout === 'split') {
          Blank()
            .hitTestBehavior(HitTestMode.None)
        }

        this.dockMainCapsule(2)
      } else {
        if (this.storyEntryOn && this.dockLayout === 'center' && this.swapSearchStoryBtn) {
          this.searchOrb(0)
        }

        this.dockMainCapsule(0)

        if (this.dockLayout === 'split') {
          Blank()
            .hitTestBehavior(HitTestMode.None)
        }

        if (this.storyEntryOn) {
          if (this.swapSearchStoryBtn) {
            if (this.dockLayout === 'split') {
              this.searchOrb(1)
            }
            this.storyOrb(2)
          } else {
            this.storyOrb(1)
            this.searchOrb(2)
          }
        } else {
          this.searchOrb(1)
        }
      }
    }
    .width(this.dockLayout === 'split' ? '100%' : undefined)
    .constraintSize(this.dockLayout === 'split' && this.winWidthVp >= BREAKPOINT_SM_END ? { maxWidth: 680 } : {})
    .padding(this.dockLayout === 'split' ? { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) } : 0)
    .margin({ bottom: this.dockBottomMargin() })
    .alignItems(VerticalAlign.Center)
    .clip(false)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.None)
    .animation(this.windowRotating ? null : Motion.baseElastic())
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 主内容区（页签保活切换，彻底脱离整宽 Tabs TabBar 触控拦截，底部区域全屏自由滑动）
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

        if (this.listenEntryOn) {
          Column() {
            ListenTabPage()
          }
          .width('100%')
          .height('100%')
          .visibility(this.tabIdx === 3 ? Visibility.Visible : Visibility.None)
        }
      }
      .width('100%')
      .height('100%')

      // 独立悬浮底栏浮岛层
      this.floatingDockBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
  }
}
