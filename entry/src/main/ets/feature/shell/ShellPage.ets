import { CommonModifier } from '@kit.ArkUI';
import { BREAKPOINT_SM_END, isCompactWidth, resolvePagePad } from '../../common/Adaptive';
import {
  DOCK_ALIGN_DEFAULT,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_STORY_POS_DEFAULT,
  dockButtonLabel,
  dockTabIdToIndex,
  normalizeDockCapsuleItems,
  parseDockKeyList,
  resolveEffectiveDockAlign,
  resolveEffectiveDockSlots,
  resolveFirstVisiblePrimaryTab,
  resolveVisiblePrimaryTabIndices
} from '../../common/DockConfig';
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
  @StorageLink('dockCustomOn') @Watch('onDockConfigChanged') dockCustomOn: boolean = false;
  @StorageLink('dockSearchPos') dockSearchPos: string = DOCK_SEARCH_POS_DEFAULT;
  @StorageLink('dockStoryPos') dockStoryPos: string = DOCK_STORY_POS_DEFAULT;
  @StorageLink('dockBarAlign') dockBarAlign: string = DOCK_ALIGN_DEFAULT;
  @StorageLink('dockCapsuleItemsKey') @Watch('onDockConfigChanged') dockCapsuleItemsKey: string = 'home,dynamic,listen,mine';
  @StorageLink('dockSlotOrderKey') dockSlotOrderKey: string = 'capsule,story,search';
  @StorageLink('dockCustomSmartGrip') dockCustomSmartGrip: boolean = false;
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
  private readonly searchTabNodeId: string = HeroTransition.allocId('search_tab');
  private readonly storyTabNodeId: string = HeroTransition.allocId('story_tab');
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
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn
    );
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    if (saved !== undefined && visibleTabs.indexOf(saved) >= 0) {
      this.tabIdx = saved;
    } else {
      const defTabRaw: number = PrefsStore.settings().defaultStartTab;
      const defTab: number = visibleTabs.indexOf(defTabRaw) >= 0
        ? defTabRaw
        : resolveFirstVisiblePrimaryTab(this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn);
      this.tabIdx = defTab;
      AppStorage.setOrCreate('shellTab', defTab);
    }
  }

  private ensureCurrentTabVisible(): void {
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn
    );
    if (visibleTabs.indexOf(this.tabIdx) < 0) {
      const fallback: number = visibleTabs.length > 0 ? visibleTabs[0] : 0;
      this.tabIdx = fallback;
      AppStorage.setOrCreate('shellTab', fallback);
      setDockHidden(false);
      setTopBarHidden(false);
    }
  }

  private onDockConfigChanged(): void {
    this.ensureCurrentTabVisible();
  }

  private onListenEntryChanged(): void {
    this.ensureCurrentTabVisible();
  }

  private onExternalShellTab(): void {
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn
    );
    if (visibleTabs.indexOf(this.externalShellTab) >= 0 && this.externalShellTab !== this.tabIdx) {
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

  private customCapsuleItems(): string[] {
    return normalizeDockCapsuleItems(
      parseDockKeyList(this.dockCapsuleItemsKey),
      this.dockSearchPos,
      this.dockStoryPos
    );
  }

  private customVisibleSlots(): string[] {
    return resolveEffectiveDockSlots(
      this.dockSlotOrderKey,
      this.dockSearchPos,
      this.dockStoryPos,
      this.smartGripOn,
      this.smartGripSide,
      this.dockCustomSmartGrip
    );
  }

  private effectiveDockAlign(): string {
    return resolveEffectiveDockAlign(
      this.dockCustomOn,
      this.dockBarAlign,
      this.dockLayout,
      this.smartGripOn,
      this.smartGripSide,
      this.dockCustomSmartGrip
    );
  }

  private shouldInsertSplitSpacerAfter(slots: string[], idx: number, align: string): boolean {
    if (align !== 'split' || slots.length < 2 || idx >= slots.length - 1) {
      return false;
    }
    if (slots.length === 2) {
      return idx === 0;
    }
    if (slots[0] === 'capsule') {
      return idx === 0;
    }
    if (slots[2] === 'capsule') {
      return idx === 1;
    }
    return true;
  }

  private resolvedCapsuleWidth(): number {
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
    if (!this.dockCustomOn) {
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
      const sidePad: number = this.dockLayout === 'split' ? resolvePagePad(winW) : 12;
      const orbCount: number = this.storyEntryOn ? 2 : 1;
      const maxAvail: number = Math.max(150, Math.floor(winW - sidePad * 2 - orbCount * this.orbSize() - orbCount * this.dockGap()));
      return Math.min(desired, maxAvail);
    }

    const items: string[] = this.customCapsuleItems();
    const count: number = Math.max(1, items.length);
    const slots: string[] = this.customVisibleSlots();
    const orbCount: number = Math.max(0, slots.length - 1);
    let perTab: number;
    if (this.dockWidth === 'standard') {
      perTab = count >= 5 ? 64 : 70;
    } else if (this.dockWidth === 'compact') {
      perTab = count >= 5 ? 56 : 60;
    } else if (this.dockWidth === 'mini') {
      perTab = count >= 5 ? 48 : 52;
    } else {
      if (this.winWidthVp >= BREAKPOINT_SM_END) {
        perTab = orbCount >= 2 ? 64 : 72;
      } else if (this.winWidthVp < 370) {
        perTab = orbCount >= 2 ? 54 : (count >= 5 ? 56 : 62);
      } else {
        perTab = orbCount >= 2 ? 58 : (count >= 5 ? 60 : 68);
      }
    }
    const maxTarget: number = this.winWidthVp >= BREAKPOINT_SM_END ? 420 : 356;
    const desired: number = Math.min(maxTarget, Math.max(84, count * perTab + 14));
    const align: string = this.effectiveDockAlign();
    const sidePad: number = align === 'center' ? 12 : resolvePagePad(winW);
    const maxAvail: number = Math.max(84, Math.floor(winW - sidePad * 2 - orbCount * this.orbSize() - orbCount * this.dockGap()));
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

  private openSearchFromNode(nodeId: string, radiusVp: number): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'search') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForSearch(this.getUIContext(), nodeId, radiusVp);
    } else {
      HeroTransition.clearPendingSearchSource();
    }
    this.pushAfterCleanNav('search', null);
  }

  private openSearch(): void {
    this.openSearchFromNode(this.searchOrbNodeId, this.orbSize() / 2);
  }

  private openStoryFromNode(nodeId: string, radiusVp: number): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'story') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForStory(this.getUIContext(), nodeId, radiusVp);
    } else {
      HeroTransition.clearPendingStorySource();
    }
    const p: StoryRouteParam = {};
    this.pushAfterCleanNav('story', p);
  }

  private openStory(): void {
    this.openStoryFromNode(this.storyOrbNodeId, this.orbSize() / 2);
  }

  private isDockCollapsed(): boolean {
    return (this.tabIdx === 0 || this.tabIdx === 1 || this.tabIdx === 3) && this.dockAutoHide && this.dockHidden;
  }

  /** 方向感知阶梯延时：隐藏时右侧浮岛先退，恢复时左侧浮岛先回 */
  private dockPartAnim(orderFromLeft: number): AnimateParam {
    const hiding: boolean = this.isDockCollapsed();
    const totalParts: number = this.dockCustomOn ? Math.max(1, this.customVisibleSlots().length) : 3;
    const maxRank: number = Math.max(0, totalParts - 1);
    const rank: number = hiding ? Math.max(0, maxRank - orderFromLeft) : orderFromLeft;
    return Motion.oneByOneAnim(rank, this.motionMode, 34, 8);
  }

  private dockTabLabelFontSize(): number {
    if (this.isCompactViewport()) {
      return 9.5;
    }
    if (this.dockCustomOn && this.customCapsuleItems().length >= 5) {
      return 9.5;
    }
    return 10.5;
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
          .fontSize(this.dockTabLabelFontSize())
          .maxFontScale(1.15)
          .maxLines(1)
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
  dockActionTabButton(id: string) {
    Column({ space: (this.dockWidth === 'mini' || this.isCompactViewport()) ? 1 : 3 }) {
      SymbolGlyph(id === 'story' ? $r('sys.symbol.play_circle_fill') : $r('sys.symbol.magnifyingglass'))
        .fontSize((this.dockWidth === 'mini' || this.isCompactViewport()) ? 19 : 21)
        .maxFontScale(1.15)
        .fontColor([id === 'story'
          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          : Mat.dockTabIcon(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength)])
      if (this.dockWidth !== 'mini') {
        Text(dockButtonLabel(id))
          .fontSize(this.dockTabLabelFontSize())
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.dockTabFg(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength))
      }
    }
    .id(id === 'story' ? this.storyTabNodeId : this.searchTabNodeId)
    .layoutWeight(1)
    .height('100%')
    .borderRadius(Tokens.rPill)
    .backgroundColor(Color.Transparent)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      if (id === 'story') {
        this.openStoryFromNode(this.storyTabNodeId, this.orbSize() / 2);
      } else {
        this.openSearchFromNode(this.searchTabNodeId, this.orbSize() / 2);
      }
    })
  }

  @Builder
  dockMainCapsuleBar() {
    Row() {
      if (!this.dockCustomOn) {
        this.dockTabButton(0, '首页')
        this.dockTabButton(1, '动态')
        if (this.listenEntryOn) {
          this.dockTabButton(3, '听')
        }
        this.dockTabButton(2, '我的')
      } else {
        ForEach(this.customCapsuleItems(), (id: string) => {
          if (id === 'search' || id === 'story') {
            this.dockActionTabButton(id)
          } else {
            this.dockTabButton(dockTabIdToIndex(id), dockButtonLabel(id))
          }
        }, (id: string) => 'cap_' + id)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 5, right: 5, top: 4, bottom: 4 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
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
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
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
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.dockGlassStrength))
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

  @Builder
  dockSlotAt(idx: number) {
    if (idx < this.customVisibleSlots().length) {
      if (this.customVisibleSlots()[idx] === 'capsule') {
        this.dockMainCapsule(idx)
      } else if (this.customVisibleSlots()[idx] === 'search') {
        this.searchOrb(idx)
      } else if (this.customVisibleSlots()[idx] === 'story') {
        this.storyOrb(idx)
      }
    }
  }

  /** 底部悬浮液态玻璃导航栏浮岛行：各浮岛各自独立挂紧贴尺寸的横向 Tabs，空白边距/上下留白/浮岛间隙及自动隐藏态 100% 透传底层滑动 */
  @Builder
  floatingDockBar() {
    Row({ space: this.dockGap() }) {
      if (!this.dockCustomOn) {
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
      } else {
        this.dockSlotAt(0)
        if (this.shouldInsertSplitSpacerAfter(this.customVisibleSlots(), 0, this.effectiveDockAlign())) {
          Blank()
            .hitTestBehavior(HitTestMode.None)
        }
        this.dockSlotAt(1)
        if (this.shouldInsertSplitSpacerAfter(this.customVisibleSlots(), 1, this.effectiveDockAlign())) {
          Blank()
            .hitTestBehavior(HitTestMode.None)
        }
        this.dockSlotAt(2)
      }
    }
    .width(this.effectiveDockAlign() === 'center' ? undefined : '100%')
    .justifyContent(
      this.effectiveDockAlign() === 'right'
        ? FlexAlign.End
        : (this.effectiveDockAlign() === 'left' ? FlexAlign.Start : FlexAlign.Center)
    )
    .constraintSize(
      this.effectiveDockAlign() === 'split' && this.winWidthVp >= BREAKPOINT_SM_END
        ? { maxWidth: 680 }
        : {}
    )
    .padding(
      this.effectiveDockAlign() === 'center'
        ? 0
        : { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) }
    )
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
