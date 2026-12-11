import { CommonModifier, curves } from '@kit.ArkUI';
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

const DOCK_SWAP_ORB_SPRING: ICurve = curves.springMotion(0.46, 0.78);
const DOCK_SWAP_STORY_SPRING: ICurve = curves.springMotion(0.48, 0.80);
const DOCK_SWAP_CAPSULE_SPRING: ICurve = curves.springMotion(0.50, 0.84);
const DOCK_SWAP_CLASSIC_SPRING: ICurve = curves.springMotion(0.36, 0.86);
const DOCK_SWAP_ICON_SPRING: ICurve = curves.springMotion(0.36, 0.72);

/**
 * 主外壳（首页 / 动态 / 我的 + 独立悬浮圆形搜索键 + 可选 Story 竖屏连刷入口）：
 * - 页签图标使用原生 ReplaceSymbolEffect 矢量形变，拒绝双重按压过缩；
 * - 底部悬浮胶囊与圆钮采用单树常驻定位 + 智感握姿左右手错层交叉弹簧互换动效，切换握持手时圆钮轻盈跃过主胶囊完成互换；
 * - 悬浮层统一使用 Rosen GPU .backgroundEffect，完整兼容沉浸光感与经典实色双皮肤。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChanged') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') dockGlassStrength: number = DOCK_GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('dockWidth') dockWidth: string = 'auto';
  @StorageLink('dockLayout') @Watch('onDockSlotsChanged') dockLayout: string = 'center';
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') dockHidden: boolean = false;
  @StorageLink('dockCustomOn') @Watch('onDockConfigChanged') dockCustomOn: boolean = false;
  @StorageLink('dockSearchPos') @Watch('onDockSlotsChanged') dockSearchPos: string = DOCK_SEARCH_POS_DEFAULT;
  @StorageLink('dockStoryPos') @Watch('onDockSlotsChanged') dockStoryPos: string = DOCK_STORY_POS_DEFAULT;
  @StorageLink('dockBarAlign') @Watch('onDockSlotsChanged') dockBarAlign: string = DOCK_ALIGN_DEFAULT;
  @StorageLink('dockCapsuleItemsKey') @Watch('onDockConfigChanged') dockCapsuleItemsKey: string = 'home,dynamic,listen,mine';
  @StorageLink('dockSlotOrderKey') @Watch('onDockSlotsChanged') dockSlotOrderKey: string = 'capsule,story,search';
  @StorageLink('dockCustomSmartGrip') @Watch('onDockSlotsChanged') dockCustomSmartGrip: boolean = false;
  @StorageLink('storyEntryOn') @Watch('onDockSlotsChanged') storyEntryOn: boolean = false;
  @StorageLink('swapSearchStoryBtn') @Watch('onDockSlotsChanged') swapSearchStoryBtn: boolean = false;
  @StorageLink('listenEntryOn') @Watch('onListenEntryChanged') listenEntryOn: boolean = true;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('smartGripOn') @Watch('onDockSlotsChanged') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') @Watch('onDockSlotsChanged') smartGripSide: string = 'right';

  @StorageLink('shellTab') @Watch('onExternalShellTab') externalShellTab: number = -1;

  @State private tabIdx: number = 0;
  @State private tabSwitchTick: number = -1;
  @State private dockHostWidthVp: number = 0;
  @State private dockLayoutReady: boolean = false;
  @State private dockSwapElevated: boolean = false;
  @State private dockSwapSearchLiftY: number = 0;
  @State private dockSwapSearchScale: number = 1;
  @State private dockSwapSearchTilt: number = 0;
  @State private dockSwapStoryLiftY: number = 0;
  @State private dockSwapStoryScale: number = 1;
  @State private dockSwapStoryTilt: number = 0;
  @State private dockSwapCapLiftY: number = 0;
  @State private dockSwapCapScale: number = 1;
  private readonly searchOrbNodeId: string = HeroTransition.allocId('search_orb');
  private readonly storyOrbNodeId: string = HeroTransition.allocId('story_orb');
  private readonly searchTabNodeId: string = HeroTransition.allocId('search_tab');
  private readonly storyTabNodeId: string = HeroTransition.allocId('story_tab');
  private readonly capsuleBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly searchBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly storyBarModifier: CommonModifier = new CommonModifier().clip(false);
  private deferredPushTimer: number = -1;
  private dockReadyTimer: number = -1;
  private dockSwapMidTimer: number = -1;
  private dockSwapEndTimer: number = -1;
  private lastDockSlotSig: string = '';

  aboutToDisappear(): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    if (this.dockReadyTimer >= 0) {
      clearTimeout(this.dockReadyTimer);
      this.dockReadyTimer = -1;
    }
    this.clearDockSwapTimers();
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
    this.lastDockSlotSig = this.resolvedDockSlots().join(',');
    this.armDockPositionAnimSoon();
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

  private clearDockSwapTimers(): void {
    if (this.dockSwapMidTimer >= 0) {
      clearTimeout(this.dockSwapMidTimer);
      this.dockSwapMidTimer = -1;
    }
    if (this.dockSwapEndTimer >= 0) {
      clearTimeout(this.dockSwapEndTimer);
      this.dockSwapEndTimer = -1;
    }
  }

  private resetDockSwapPulse(clearElevation: boolean): void {
    if (this.dockSwapMidTimer >= 0) {
      clearTimeout(this.dockSwapMidTimer);
      this.dockSwapMidTimer = -1;
    }
    if (clearElevation) {
      if (this.dockSwapEndTimer >= 0) {
        clearTimeout(this.dockSwapEndTimer);
        this.dockSwapEndTimer = -1;
      }
      this.dockSwapElevated = false;
    }
    this.dockSwapSearchLiftY = 0;
    this.dockSwapSearchScale = 1;
    this.dockSwapSearchTilt = 0;
    this.dockSwapStoryLiftY = 0;
    this.dockSwapStoryScale = 1;
    this.dockSwapStoryTilt = 0;
    this.dockSwapCapLiftY = 0;
    this.dockSwapCapScale = 1;
  }

  private armDockPositionAnimSoon(): void {
    if (this.dockLayoutReady) {
      return;
    }
    if (this.dockReadyTimer >= 0) {
      clearTimeout(this.dockReadyTimer);
    }
    this.dockReadyTimer = setTimeout(() => {
      this.dockReadyTimer = -1;
      this.dockLayoutReady = true;
    }, 80);
  }

  private onWindowRotatingChanged(): void {
    if (this.windowRotating) {
      this.resetDockSwapPulse(true);
    }
  }

  private onDockConfigChanged(): void {
    this.ensureCurrentTabVisible();
    this.onDockSlotsChanged();
  }

  private didSlotCrossAny(slotId: string, prev: string[], next: string[]): boolean {
    const pIdx: number = prev.indexOf(slotId);
    const nIdx: number = next.indexOf(slotId);
    if (pIdx < 0 || nIdx < 0) {
      return false;
    }
    for (let i = 0; i < prev.length; i++) {
      const other: string = prev[i];
      if (other === slotId) {
        continue;
      }
      const on: number = next.indexOf(other);
      if (on >= 0 && ((pIdx < i && nIdx > on) || (pIdx > i && nIdx < on))) {
        return true;
      }
    }
    return false;
  }

  private didSlotsSwapOrder(prev: string[], next: string[]): boolean {
    if (prev.length < 2 || next.length < 2) {
      return false;
    }
    for (let i = 0; i < prev.length; i++) {
      const na: number = next.indexOf(prev[i]);
      if (na < 0) {
        continue;
      }
      for (let j = i + 1; j < prev.length; j++) {
        const nb: number = next.indexOf(prev[j]);
        if (nb >= 0 && na > nb) {
          return true;
        }
      }
    }
    return false;
  }

  private slotMoveDirection(slotId: string, prev: string[], next: string[]): number {
    const pIdx: number = prev.indexOf(slotId);
    const nIdx: number = next.indexOf(slotId);
    if (pIdx < 0 || nIdx < 0 || pIdx === nIdx) {
      return 0;
    }
    return nIdx > pIdx ? 1 : -1;
  }

  private onDockSlotsChanged(): void {
    const nextSlots: string[] = this.resolvedDockSlots();
    const nextSig: string = nextSlots.join(',');
    if (nextSig === this.lastDockSlotSig) {
      return;
    }
    const prevSlots: string[] = this.lastDockSlotSig !== '' ? this.lastDockSlotSig.split(',') : [];
    this.lastDockSlotSig = nextSig;
    if (!this.dockLayoutReady || this.windowRotating || this.isDockCollapsed()) {
      return;
    }
    if (!this.didSlotsSwapOrder(prevSlots, nextSlots)) {
      return;
    }
    this.triggerDockSwapPulse(prevSlots, nextSlots);
  }

  /** 智感握姿左右手切换 / 底栏浮岛互换时的二段式错层交错动效（搜索圆钮轻盈跃过主胶囊，主胶囊微幅让位承接） */
  private triggerDockSwapPulse(prevSlots: string[], nextSlots: string[]): void {
    this.clearDockSwapTimers();
    const vivid: boolean = Motion.isFlagship(this.motionMode);
    const capCrossed: boolean = this.didSlotCrossAny('capsule', prevSlots, nextSlots);
    const searchCrossed: boolean = this.didSlotCrossAny('search', prevSlots, nextSlots);
    const storyCrossed: boolean = this.didSlotCrossAny('story', prevSlots, nextSlots);
    const searchDir: number = this.slotMoveDirection('search', prevSlots, nextSlots);
    const storyDir: number = this.slotMoveDirection('story', prevSlots, nextSlots);

    this.dockSwapElevated = searchCrossed || storyCrossed;

    if (searchCrossed) {
      this.dockSwapSearchLiftY = vivid ? -10 : -6;
      this.dockSwapSearchScale = vivid ? 1.10 : 1.06;
      this.dockSwapSearchTilt = searchDir * (vivid ? 22 : 12);
    } else {
      this.dockSwapSearchLiftY = 0;
      this.dockSwapSearchScale = 1;
      this.dockSwapSearchTilt = 0;
    }

    if (storyCrossed) {
      if (!capCrossed && searchCrossed) {
        this.dockSwapStoryLiftY = vivid ? 5 : 3;
        this.dockSwapStoryScale = vivid ? 0.94 : 0.97;
      } else {
        this.dockSwapStoryLiftY = vivid ? -7 : -4;
        this.dockSwapStoryScale = vivid ? 1.07 : 1.04;
      }
      this.dockSwapStoryTilt = storyDir * (vivid ? 16 : 10);
    } else {
      this.dockSwapStoryLiftY = 0;
      this.dockSwapStoryScale = 1;
      this.dockSwapStoryTilt = 0;
    }

    if (capCrossed) {
      this.dockSwapCapLiftY = vivid ? 3 : 1.5;
      this.dockSwapCapScale = vivid ? 0.95 : 0.975;
    } else {
      this.dockSwapCapLiftY = 0;
      this.dockSwapCapScale = 1;
    }

    this.dockSwapMidTimer = setTimeout(() => {
      this.dockSwapMidTimer = -1;
      this.dockSwapSearchLiftY = 0;
      this.dockSwapSearchScale = 1;
      this.dockSwapSearchTilt = 0;
      this.dockSwapStoryLiftY = 0;
      this.dockSwapStoryScale = 1;
      this.dockSwapStoryTilt = 0;
      this.dockSwapCapLiftY = 0;
      this.dockSwapCapScale = 1;
    }, vivid ? 140 : 115);

    this.dockSwapEndTimer = setTimeout(() => {
      this.dockSwapEndTimer = -1;
      this.dockSwapElevated = false;
    }, vivid ? 520 : 400);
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

  private dockViewportWidth(): number {
    if (this.dockHostWidthVp > 100) {
      return this.dockHostWidthVp;
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private resolvedDockSlots(): string[] {
    if (this.dockCustomOn) {
      return this.customVisibleSlots();
    }
    if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
      if (this.storyEntryOn) {
        return this.swapSearchStoryBtn
          ? ['story', 'search', 'capsule']
          : ['search', 'story', 'capsule'];
      }
      return ['search', 'capsule'];
    }
    if (this.storyEntryOn) {
      if (this.swapSearchStoryBtn) {
        return this.dockLayout === 'center'
          ? ['search', 'capsule', 'story']
          : ['capsule', 'search', 'story'];
      }
      return ['capsule', 'story', 'search'];
    }
    return ['capsule', 'search'];
  }

  private hasDockSlot(slotId: string): boolean {
    return this.resolvedDockSlots().indexOf(slotId) >= 0;
  }

  private dockSlotOrderOf(slotId: string): number {
    const idx: number = this.resolvedDockSlots().indexOf(slotId);
    return idx >= 0 ? idx : 0;
  }

  private shouldAnimateDockPosition(): boolean {
    return this.dockLayoutReady && !this.windowRotating;
  }

  private dockSwapAnim(slotId: string): AnimateParam {
    if (!Motion.isFlagship(this.motionMode)) {
      const classicOpts: AnimateParam = { curve: DOCK_SWAP_CLASSIC_SPRING };
      return classicOpts;
    }
    if (slotId === 'search') {
      const searchOpts: AnimateParam = { curve: DOCK_SWAP_ORB_SPRING };
      return searchOpts;
    }
    if (slotId === 'story') {
      const storyOpts: AnimateParam = { delay: 14, curve: DOCK_SWAP_STORY_SPRING };
      return storyOpts;
    }
    const capOpts: AnimateParam = { delay: 16, curve: DOCK_SWAP_CAPSULE_SPRING };
    return capOpts;
  }

  private dockSwapIconAnim(): AnimateParam {
    const opts: AnimateParam = {
      curve: Motion.isFlagship(this.motionMode) ? DOCK_SWAP_ICON_SPRING : Motion.springSnappy
    };
    return opts;
  }

  private dockSlotLeftVp(slotId: string): number {
    const slots: string[] = this.resolvedDockSlots();
    const idx: number = slots.indexOf(slotId);
    if (idx < 0) {
      return 0;
    }
    const winW: number = this.dockViewportWidth();
    const gap: number = this.dockGap();
    const align: string = this.effectiveDockAlign();
    const capW: number = this.resolvedCapsuleWidth();
    const orbW: number = this.orbSize();

    const widths: number[] = [];
    let totalContentW: number = 0;
    for (let i = 0; i < slots.length; i++) {
      const w: number = slots[i] === 'capsule' ? capW : orbW;
      widths.push(w);
      totalContentW += w;
    }
    if (slots.length > 1) {
      totalContentW += (slots.length - 1) * gap;
    }

    if (align === 'center' || (align === 'split' && slots.length < 2)) {
      let cursor: number = Math.max(0, (winW - totalContentW) * 0.5);
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }

    const sidePad: number = resolvePagePad(winW);
    const containerW: number = (align === 'split' && winW >= BREAKPOINT_SM_END) ? Math.min(winW, 680) : winW;
    const containerLeft: number = (winW - containerW) * 0.5;
    const innerLeft: number = containerLeft + sidePad;
    const innerRight: number = containerLeft + containerW - sidePad;

    if (align === 'left') {
      let cursor: number = innerLeft;
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }
    if (align === 'right') {
      let cursor: number = Math.max(innerLeft, innerRight - totalContentW);
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }

    if (slots.length === 2) {
      if (idx === 0) {
        return innerLeft;
      }
      return Math.max(innerLeft + widths[0] + gap, innerRight - widths[1]);
    }

    if (slots[0] === 'capsule') {
      if (idx === 0) {
        return innerLeft;
      }
      const rightGroupW: number = widths[1] + gap + widths[2];
      const rightStart: number = Math.max(innerLeft + widths[0] + gap, innerRight - rightGroupW);
      return idx === 1 ? rightStart : (rightStart + widths[1] + gap);
    }
    if (slots[2] === 'capsule') {
      if (idx === 0) {
        return innerLeft;
      }
      if (idx === 1) {
        return innerLeft + widths[0] + gap;
      }
      return Math.max(innerLeft + widths[0] + gap + widths[1] + gap, innerRight - widths[2]);
    }
    const leftEdge: number = innerLeft;
    const rightX: number = Math.max(leftEdge + widths[0] + gap + widths[1] + gap, innerRight - widths[2]);
    if (idx === 0) {
      return leftEdge;
    }
    if (idx === 2) {
      return rightX;
    }
    const midStart: number = leftEdge + widths[0];
    const midSpan: number = rightX - midStart;
    return midStart + Math.max(gap, (midSpan - widths[1]) * 0.5);
  }

  private resolvedCapsuleWidth(): number {
    const winW: number = this.dockViewportWidth();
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
        if (winW >= BREAKPOINT_SM_END) {
          desired = fourTabs
            ? (this.storyEntryOn ? 260 : 292)
            : (this.storyEntryOn ? 220 : 256);
        } else {
          desired = winW < 370 ? base - 16 : base;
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
      if (winW >= BREAKPOINT_SM_END) {
        perTab = orbCount >= 2 ? 64 : 72;
      } else if (winW < 370) {
        perTab = orbCount >= 2 ? 54 : (count >= 5 ? 56 : 62);
      } else {
        perTab = orbCount >= 2 ? 58 : (count >= 5 ? 60 : 68);
      }
    }
    const maxTarget: number = winW >= BREAKPOINT_SM_END ? 420 : 356;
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
    const totalParts: number = Math.max(1, this.resolvedDockSlots().length);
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
  dockMainCapsule() {
    Stack() {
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
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('capsule')))
    .width(this.resolvedCapsuleWidth())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('capsule'), y: this.dockSwapCapLiftY })
    .scale({ x: this.dockSwapCapScale, y: this.dockSwapCapScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('capsule') : null)
    .zIndex(this.dockSwapElevated ? 2 : 1)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  @Builder
  searchOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(21)
        .maxFontScale(1.15)
        .fontColor([Mat.dockIcon(this.themeDark, this.hdsOn, this.materialQuality, this.dockGlassStrength)])
        .rotate({ angle: this.dockSwapSearchTilt })
        .animation(this.shouldAnimateDockPosition() ? this.dockSwapIconAnim() : null)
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
  searchOrb() {
    Stack() {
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
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('search')))
    .width(this.orbSize())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('search'), y: this.dockSwapSearchLiftY })
    .scale({ x: this.dockSwapSearchScale, y: this.dockSwapSearchScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('search') : null)
    .zIndex(this.dockSwapElevated ? 5 : 2)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  @Builder
  storyOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.play_circle_fill'))
        .fontSize(22)
        .maxFontScale(1.15)
        .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
        .rotate({ angle: this.dockSwapStoryTilt })
        .animation(this.shouldAnimateDockPosition() ? this.dockSwapIconAnim() : null)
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
  storyOrb() {
    Stack() {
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
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? 112 : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('story')))
    .width(this.orbSize())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('story'), y: this.dockSwapStoryLiftY })
    .scale({ x: this.dockSwapStoryScale, y: this.dockSwapStoryScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('story') : null)
    .zIndex(this.dockSwapElevated ? 4 : 2)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  /** 底部悬浮液态玻璃导航栏浮岛层：单树常驻定位（零销毁重建），左右手切换时搜索/Story 圆钮与主胶囊以弹簧错层交叉滑行互换，空白边距与间隙 100% 透传底层滑动 */
  @Builder
  floatingDockBar() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.dockMainCapsule()
      if (this.hasDockSlot('story')) {
        this.storyOrb()
      }
      if (this.hasDockSlot('search')) {
        this.searchOrb()
      }
    }
    .width('100%')
    .height(this.orbSize())
    .margin({ bottom: this.dockBottomMargin() })
    .clip(false)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.None)
    .onAreaChange((_o: Area, n: Area) => {
      const w: number = Number(n.width);
      if (Number.isFinite(w) && w > 100 && Math.abs(w - this.dockHostWidthVp) > 0.5) {
        const firstMeasure: boolean = this.dockHostWidthVp <= 0;
        this.dockHostWidthVp = w;
        if (firstMeasure && !this.dockLayoutReady) {
          this.armDockPositionAnimSoon();
        }
      }
    })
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
