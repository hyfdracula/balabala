import { CommonModifier } from '@kit.ArkUI';
import {
  DOCK_ACTIVE_BG_DEFAULT,
  dockButtonLabel,
  dockItemSymbol,
  dockItemTitle,
  dockTabIdToIndex,
  isDockPrimaryId,
  shouldAccentDockItemIcon,
  shouldShowDockActiveBg
} from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import {
  DOCK_GLASS_STRENGTH_DEFAULT,
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_DOCK_ON_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import {
  SideRailMetrics,
  TABLET_NAV_MODE_SIDE_LEFT,
  TABLET_NAV_MODE_SIDE_RIGHT,
  TABLET_SIDE_RAIL_COLLAPSED_HEIGHT_VP,
  TABLET_SIDE_RAIL_COLLAPSED_WIDTH_VP,
  TABLET_SIDE_RAIL_EDGE_MARGIN_VP,
  TabletNavMode,
  resolveSideRailMetrics,
  shouldCollapseSideRailOnSwipe,
  shouldExpandSideRailOnSwipe
} from '../../common/TabletNavPolicy';
import { Tokens } from '../../common/Tokens';

/**
 * 平板 / 大屏可选「可收起悬浮侧边导航栏」（仅在宽屏 >= 600vp 且用户主动选用左/右侧栏时挂载，默认保持底部悬浮栏）：
 * - 独立悬浮液态玻璃竖向胶囊，完整复用 API 26 Tabs(BarPosition.End) + CommonModifier 原生 ImmersiveMaterial 作用域；
 * - 内置一键「收起/展开」按钮，并支持向外轻滑收起、向内轻滑展开，收起后缩为纤细边缘拉手，绝不强制占屏；
 * - 全程外层 HitTestMode.None 透传空白区触控，纵向尺寸经 resolveSideRailMetrics 严格避让顶栏与底部手势条。
 */
@Component
export struct ShellSideNavRail {
  @Prop side: TabletNavMode = TABLET_NAV_MODE_SIDE_LEFT;
  @Prop tabIdx: number = 0;
  @Prop tabSwitchTick: number = -1;
  @Prop collapsed: boolean = false;
  @Prop autoHidden: boolean = false;
  @Prop items: string[] = ['home', 'dynamic', 'listen', 'mine', 'search'];
  @Prop searchHeroNodeId: string = '';
  @Prop storyHeroNodeId: string = '';
  @Prop dynBadgeVisible: boolean = false;
  @Prop dynBadgeDotOnly: boolean = false;
  @Prop dynBadgeText: string = '';
  @Prop dynBadgeNumeric: number = 0;
  @Prop dynBadgeAllowNumericAnim: boolean = false;
  @Prop mineUnreadMsg: number = 0;
  @Prop iconOnly: boolean = false;

  onSelectItem: (itemId: string, sourceNodeId: string) => void = () => {};
  onToggleCollapsed: (nextCollapsed: boolean) => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') dockGlassStrength: number = DOCK_GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_DOCK_ON) glassDockOn: boolean = GLASS_DOCK_ON_DEFAULT;
  @StorageLink(StorageKeys.DOCK_ACTIVE_BG) dockActiveBg: boolean = DOCK_ACTIVE_BG_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  private readonly railBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly handleBarModifier: CommonModifier = new CommonModifier().clip(false);

  private isRightSide(): boolean {
    return this.side === TABLET_NAV_MODE_SIDE_RIGHT;
  }

  private isDockGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassDockOn);
  }

  private metrics(): SideRailMetrics {
    return resolveSideRailMetrics(
      this.winHeightVp,
      this.items.length,
      this.iconOnly,
      this.topInset,
      this.bottomInset
    );
  }

  private isItemActive(id: string): boolean {
    return isDockPrimaryId(id) && dockTabIdToIndex(id) === this.tabIdx;
  }

  private itemNodeId(id: string): string {
    if (id === 'search' && this.searchHeroNodeId !== '') {
      return this.searchHeroNodeId;
    }
    if (id === 'story' && this.storyHeroNodeId !== '') {
      return this.storyHeroNodeId;
    }
    return 'side_rail_tab_' + id;
  }

  private badgeOffsetX(text: string): number {
    if (text.length >= 3) {
      return 10;
    }
    if (text.length === 2) {
      return 8;
    }
    return 6;
  }

  private hiddenTranslateX(): number {
    const dist: number = this.metrics().railWidthVp + TABLET_SIDE_RAIL_EDGE_MARGIN_VP + 24;
    return this.isRightSide() ? dist : -dist;
  }

  private centerMarginTopVp(): number {
    const m: SideRailMetrics = this.metrics();
    const safeH: number = this.winHeightVp > 200 ? this.winHeightVp : 760;
    const availH: number = Math.max(m.containerHeightVp, safeH - m.topSafeClearanceVp - m.bottomSafeClearanceVp);
    const centered: number = Math.round(m.topSafeClearanceVp + (availH - m.containerHeightVp) * 0.5);
    return Math.max(m.topSafeClearanceVp, centered);
  }

  private handleMarginTopVp(): number {
    const m: SideRailMetrics = this.metrics();
    const safeH: number = this.winHeightVp > 200 ? this.winHeightVp : 760;
    const availH: number = Math.max(TABLET_SIDE_RAIL_COLLAPSED_HEIGHT_VP, safeH - m.topSafeClearanceVp - m.bottomSafeClearanceVp);
    return Math.round(m.topSafeClearanceVp + (availH - TABLET_SIDE_RAIL_COLLAPSED_HEIGHT_VP) * 0.5);
  }

  @Builder
  railItemsList() {
    Column({ space: 4 }) {
      ForEach(this.items, (id: string) => {
        Column({ space: 2 }) {
          Stack({ alignContent: Alignment.TopEnd }) {
            SymbolGlyph(dockItemSymbol(id, this.isItemActive(id)))
              .fontSize(this.metrics().iconSizeVp)
              .maxFontScale(1.12)
              .fontColor([
                shouldAccentDockItemIcon(id, this.isItemActive(id))
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : Mat.dockTabIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)
              ])
              .symbolEffect(Motion.replaceEffect(), isDockPrimaryId(id) ? this.tabSwitchTick : -1)

            if (id === 'dynamic' && this.dynBadgeVisible) {
              Stack() {
                if (this.dynBadgeDotOnly) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(3.5)
                    .backgroundColor('#EF4444')
                    .offset({ x: 3, y: -2 })
                } else {
                  Text(this.dynBadgeText)
                    .fontSize(8)
                    .maxFontScale(1.1)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .textAlign(TextAlign.Center)
                    .constraintSize({ minWidth: 13 })
                    .padding({ left: 3, right: 3, top: 0.5, bottom: 0.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#EF4444')
                    .contentTransition(this.dynBadgeAllowNumericAnim
                      ? Motion.numTransitionIfPos(this.dynBadgeNumeric)
                      : undefined)
                    .offset({ x: this.badgeOffsetX(this.dynBadgeText), y: -4 })
                }
              }
              .id('side_rail_dynamic_badge')
              .clip(false)
              .hitTestBehavior(HitTestMode.None)
            } else if (id === 'message' && this.mineUnreadMsg > 0) {
              Text(this.mineUnreadMsg > 99 ? '99+' : String(this.mineUnreadMsg))
                .fontSize(8)
                .maxFontScale(1.1)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 3.5, right: 3.5, top: 0.5, bottom: 0.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#EF4444')
                .offset({ x: 6, y: -4 })
                .hitTestBehavior(HitTestMode.None)
            }
          }
          .clip(false)

          if (this.metrics().showLabels) {
            Text(dockButtonLabel(id))
              .fontSize(this.metrics().labelFontSizeVp)
              .maxFontScale(1.12)
              .maxLines(1)
              .fontWeight(this.isItemActive(id) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.isItemActive(id)
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Mat.dockTabFg(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
          }
        }
        .id(this.itemNodeId(id))
        .width('100%')
        .height(this.metrics().itemHeightVp)
        .borderRadius(18)
        .backgroundColor(shouldShowDockActiveBg(this.isItemActive(id), this.dockActiveBg)
          ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          : Color.Transparent)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .accessibilityText(dockItemTitle(id))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onSelectItem(id, this.itemNodeId(id));
        })
      }, (id: string) => 'sr_' + id)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  expandedRailBar() {
    Column({ space: 0 }) {
      if (this.metrics().scrollable) {
        Scroll() {
          this.railItemsList()
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      } else {
        this.railItemsList()
      }

      Row()
        .width('64%')
        .height(0.6)
        .backgroundColor(this.themeDark ? '#28FFFFFF' : '#1F0F172A')
        .margin({ top: 4, bottom: 4 })

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.isRightSide() ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_left'))
          .fontSize(15)
          .maxFontScale(1.1)
          .fontColor([Mat.dockIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)])
      }
      .id('shell_side_rail_collapse_btn')
      .width('100%')
      .height(this.metrics().toggleBtnHeightVp)
      .borderRadius(16)
      .accessibilityText('收起侧边导航栏')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        Haptics.soft();
        this.onToggleCollapsed(true);
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 5, right: 5, top: 7, bottom: 7 })
    .borderRadius(26)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
    .alignItems(HorizontalAlign.Center)
    .gesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionEnd((evt: GestureEvent) => {
          if (shouldCollapseSideRailOnSwipe(this.side, evt.offsetX, evt.offsetY)) {
            Haptics.soft();
            this.onToggleCollapsed(true);
          }
        })
    )
  }

  @Builder
  collapsedHandleBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.isRightSide() ? $r('sys.symbol.chevron_left') : $r('sys.symbol.chevron_right'))
        .fontSize(15)
        .maxFontScale(1.1)
        .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
    }
    .id('shell_side_rail_expand_btn')
    .width('100%')
    .height('100%')
    .borderRadius(14)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
    .accessibilityText('展开侧边导航栏')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .onClick(() => {
      Haptics.tap();
      this.onToggleCollapsed(false);
    })
    .gesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
        .onActionEnd((evt: GestureEvent) => {
          if (shouldExpandSideRailOnSwipe(this.side, evt.offsetX, evt.offsetY)) {
            Haptics.tap();
            this.onToggleCollapsed(false);
          }
        })
    )
  }

  build() {
    Stack({ alignContent: this.isRightSide() ? Alignment.TopEnd : Alignment.TopStart }) {
      if (!this.collapsed) {
        Stack() {
          Tabs({ barPosition: BarPosition.End, barModifier: this.railBarModifier }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.expandedRailBar())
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
        .id('shell_side_nav_rail')
        .width(this.metrics().railWidthVp)
        .height(this.metrics().containerHeightVp)
        .margin({
          top: this.centerMarginTopVp(),
          left: this.isRightSide() ? 0 : TABLET_SIDE_RAIL_EDGE_MARGIN_VP,
          right: this.isRightSide() ? TABLET_SIDE_RAIL_EDGE_MARGIN_VP : 0
        })
        .clip(false)
        .translate({ x: this.autoHidden ? this.hiddenTranslateX() : 0 })
        .opacity(this.autoHidden ? 0 : 1)
        .animation(this.windowRotating ? null : Motion.flagshipSnappy(0, this.animationSpeed))
        .hitTestBehavior(this.autoHidden ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
        .enabled(!this.autoHidden)
      } else {
        Stack() {
          Tabs({ barPosition: BarPosition.End, barModifier: this.handleBarModifier }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.collapsedHandleBar())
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
        .id('shell_side_nav_rail_collapsed')
        .width(TABLET_SIDE_RAIL_COLLAPSED_WIDTH_VP)
        .height(TABLET_SIDE_RAIL_COLLAPSED_HEIGHT_VP)
        .margin({
          top: this.handleMarginTopVp(),
          left: this.isRightSide() ? 0 : 4,
          right: this.isRightSide() ? 4 : 0
        })
        .clip(false)
        .opacity(this.autoHidden ? 0.45 : 0.96)
        .animation(this.windowRotating ? null : Motion.fadeOpts(160, this.animationSpeed))
        .hitTestBehavior(HitTestMode.Default)
      }
    }
    .id('shell_side_nav_rail_host')
    .width('100%')
    .height('100%')
    .clip(false)
    .hitTestBehavior(HitTestMode.None)
  }
}
