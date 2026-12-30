import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import {
  FloatingBarSpec,
  FloatingTitlePill,
  GlassSymbolButton,
  SubPageBottomSpacer,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import {
  DOCK_DYNAMIC_BADGE_DOT,
  DOCK_DYNAMIC_BADGE_OFF,
  normalizeDockDynamicBadgeMode
} from '../../common/DynamicUnreadPolicy';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_STRENGTH_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { VividSpinIcon } from '../../common/MotionWidgets';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsBoxLayout,
  isContinuousPlayerInfoBox,
  resolveSettingsBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  SettingsSwitchChangeDecision,
  evaluateSettingsSwitchChange
} from './SettingsSwitchRules';
import { SettingsNewBadge } from './SettingsNewBadge';

export { SettingsNewBadge, VividSpinIcon };

export interface PickOption {
  id: string;
  label: string;
  desc?: string;
}

/**
 * 设置类二级/三级页完全悬浮零遮罩标题栏（配合 NavDestination.title(..., BarStyle.STACK) 使用）：
 * - 左：独立悬浮圆形返回钮；中左：独立悬浮液态玻璃标题胶囊；右：可选独立悬浮搜索圆钮；
 * - 支持内联展开液态玻璃搜索胶囊（位于标题栏作用域内，享受原生沉浸光感折射）。
 */
@Component
export struct SettingsHeader {
  @Prop title: string = '';
  @Prop topInset: number = 40;
  @Prop scrolled: boolean = true;
  @Prop showSearch: boolean = false;
  @Prop @Watch('onSearchOpenChanged') searchOpen: boolean = false;
  @Prop searchQuery: string = '';
  @Prop searchAutoFocus: boolean = true;
  @Prop searchGeoId: string = '';
  searchInputCtrl: TextInputController = new TextInputController();
  onBack: () => void = () => {};
  onSearchTap: () => void = () => {};
  onSearchChange: (v: string) => void = () => {};
  onSearchClose: () => void = () => {};

  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;
  private sweepFallbackTimer: number = -1;
  private sweepArmed: boolean = false;
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('settings_hdr_search');

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepArmed = true;
      this.sweepFallbackTimer = setTimeout(() => {
        this.sweepFallbackTimer = -1;
        if (this.sweepArmed) {
          this.sweepArmed = false;
          this.hdrEntered = true;
        }
      }, 480);
    } else {
      this.sweepArmed = false;
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    this.sweepArmed = false;
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    if (this.sweepFallbackTimer >= 0) {
      clearTimeout(this.sweepFallbackTimer);
      this.sweepFallbackTimer = -1;
    }
  }

  private onSearchOpenChanged(): void {
    if (!this.searchOpen) {
      KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    }
  }

  private onHeaderLaidOut(): void {
    if (!this.sweepArmed) {
      return;
    }
    this.sweepArmed = false;
    if (this.sweepFallbackTimer >= 0) {
      clearTimeout(this.sweepFallbackTimer);
      this.sweepFallbackTimer = -1;
    }
    this.sweepTimer = setTimeout(() => {
      this.sweepTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private titlePillMaxW(): number {
    const rightReserve: number = this.showSearch ? 54 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(150, this.winWidthVp - this.titleBtnRightReserveVp - pad * 2 - 40 - 10 - rightReserve);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, false),
          topInset: this.topInset,
          doubleRow: false,
          immersive: false,
          stickyScrolled: this.scrolled
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: 10 }) {
      // 返回圆钮（-64vp, 160ms）
      Row() {
        GlassSymbolButton({
          symbol: $r('sys.symbol.chevron_left'),
          label: '返回',
          btnSize: 40,
          iconSize: 20,
          onTap: () => {
            this.onBack();
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)

      if (this.searchOpen) {
        // 悬浮液态玻璃搜索输入胶囊（原生标题栏作用域内，真实折射光感）
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([this.pal.accent])
          TextInput({
            text: this.searchQuery,
            placeholder: '搜索设置，如 关闭竖屏模式、下拉全屏、画质、弹幕...',
            controller: this.searchInputCtrl
          })
            .id(this.searchGeoId !== '' ? this.searchGeoId + '_input' : 'settings_header_search_input')
            .layoutWeight(1)
            .height(36)
            .fontSize(Tokens.fsBody)
            .placeholderFont({ size: Tokens.fsBody })
            .maxFontScale(1.18)
            .padding({ left: 2, right: 2, top: 0, bottom: 0 })
            .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .placeholderColor(Mat.floatingSubFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .backgroundColor(Color.Transparent)
            .enterKeyType(EnterKeyType.Search)
            .defaultFocus(this.searchAutoFocus)
            .onFocus(() => {
              KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
            })
            .onBlur(() => {
              KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
            })
            .onChange((v: string) => {
              this.onSearchChange(v);
            })
            .onSubmit(() => {
              try {
                this.searchInputCtrl.stopEditing();
              } catch (_e) {
              }
            })
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
          }
          .id(this.searchGeoId !== '' ? this.searchGeoId + '_close_btn' : 'settings_header_search_close_btn')
          .accessibilityText(this.searchQuery !== '' ? '清空搜索词' : '关闭搜索')
          .width(26)
          .height(26)
          .borderRadius(13)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.soft();
            this.onSearchClose();
          })
        }
        .layoutWeight(1)
        .height(40)
        .padding({ left: 14, right: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
        .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
        .geometryTransition(this.searchGeoId !== '' ? Motion.geoId(this.searchGeoId) : '', { follow: false })
        .alignItems(VerticalAlign.Center)
      } else {
        // 独立悬浮标题胶囊（-110vp, 78ms）
        Row() {
          FloatingTitlePill({
            title: this.title,
            maxWidthVp: this.titlePillMaxW()
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)

        Blank()
          .hitTestBehavior(HitTestMode.None)

        // 右侧搜索钮（外层承载横扫 -150vp @ 40ms，内层独立承载 geometryTransition）
        if (this.showSearch) {
          Row() {
            Row() {
              GlassSymbolButton({
                symbol: $r('sys.symbol.magnifyingglass'),
                label: '搜索设置',
                btnSize: 40,
                iconSize: 19,
                onTap: () => {
                  this.onSearchTap();
                }
              })
            }
            .id(this.searchGeoId !== '' ? this.searchGeoId + '_btn' : 'settings_header_search_btn')
            .geometryTransition(this.searchGeoId !== '' ? Motion.geoId(this.searchGeoId) : '', { follow: false })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
        }
      }
    }
      .width('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp) + this.titleBtnRightReserveVp,
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onSizeChange(() => { this.onHeaderLaidOut(); })
  }
}

@Component
export struct SettingsGroupTitle {
  @Prop label: string = '';
  @Prop entered: boolean = true;
  @Prop distanceVp: number = -1;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private useBloom(): boolean {
    return this.distanceVp >= 0 && Motion.isFlagship(this.motionMode);
  }

  private titleBox(): SettingsBoxLayout {
    return settingsBoxLayout(this.playerInfoBoxStyle, this.winWidthVp);
  }

  build() {
    Text(this.label)
      .fontSize(Tokens.fsCaption)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.pal.dim2)
      .width('100%')
      .padding({
        left: this.titleBox().groupTitlePadLeft,
        right: this.titleBox().groupTitlePadRight,
        top: this.titleBox().continuous ? 10 : 6,
        bottom: this.titleBox().continuous ? 4 : 2
      })
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay, this.animationSpeed)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay, this.animationSpeed)
        : null)
  }
}

@Component
export struct SettingsDivider {
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.lineSoft)
  }
}

/**
 * 带纯品牌色无底块 22vp 图标（二段式 180° 欠阻尼弹簧旋正）的跳转/选择行：
 * 灵动档下随宿主卡片空间距离延迟，先快速显形再沿 Z 轴 180° 旋正回弹。
 */
@Component
export struct SettingsLinkRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop valueDotColor: string = '';
  @Prop showArrow: boolean = true;
  @Prop disabled: boolean = false;
  @Prop danger: boolean = false;
  @Prop showNewBadge: boolean = false;
  @Prop newBadgeId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('winWidthVp') winWidthVp: number = 390;

  private valueMaxWidthVp(): number {
    if (this.winWidthVp < 345) {
      return 88;
    }
    if (this.winWidthVp < 380) {
      return 108;
    }
    return 132;
  }

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        VividSpinIcon({
          symbol: this.icon,
          entered: this.entered,
          cardDelay: this.cardDelay,
          glyphSize: 22,
          slotSize: 24,
          danger: this.danger
        })
      }

      Column({ space: 3 }) {
        if (this.showNewBadge) {
          Row({ space: 5 }) {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.danger ? this.pal.err : this.pal.fg)
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            SettingsNewBadge({ badgeId: this.newBadgeId })
          }
          .width('100%')
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.danger ? this.pal.err : this.pal.fg)
        }
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        if (this.valueDotColor !== '') {
          Row()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(this.valueDotColor)
            .flexShrink(0)
        }
        if (this.valueText !== '') {
          Text(this.valueText)
            .fontSize(Tokens.fsFoot)
            .maxFontScale(1.25)
            .fontColor(this.pal.dim2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.End)
            .constraintSize({ maxWidth: this.valueMaxWidthVp() })
        }
        if (this.showArrow) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .maxFontScale(1.15)
            .fontColor([this.pal.dim2])
        }
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .opacity(this.disabled ? 0.42 : 1.0)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      if (this.disabled) {
        return;
      }
      Haptics.tap();
      this.onTap();
    })
  }
}

/**
 * 统一幂等防抖开关组件（全设置模块唯一允许直接实例化 Toggle 的出口）：
 * - 仅订阅精确的 `ACCENT_COLOR` 强调色字符串而非整包 `THEME_PALETTE`，
 *   杜绝切换 AMOLED 纯黑等背景色变更时误脏化全页开关并触发旧 `@Prop` 重建回弹（#646）；
 * - 派发 `onChanged(val)` 前先将本地 `@Prop isOn` 同步为目标值，避免同步副作用重渲染把原生 `Toggle` 打回旧值；
 *   若父级后续主动拒绝并下发旧值，`@Prop` 仍会被父级 `updateStateVars` 权威覆盖并自然复位。
 */
@Component
export struct SettingsSwitch {
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  onChanged: (on: boolean) => void = () => {};

  @StorageLink(StorageKeys.ACCENT_COLOR) accentColor: string = Tokens.accent;

  build() {
    Toggle({ type: ToggleType.Switch, isOn: this.isOn })
      .selectedColor(this.accentColor)
      .enabled(!this.disabled)
      .onChange((val: boolean) => {
        const decision: SettingsSwitchChangeDecision =
          evaluateSettingsSwitchChange(val, this.isOn, this.disabled);
        if (!decision.shouldDispatch) {
          return;
        }
        this.isOn = decision.nextLocalIsOn;
        Haptics.toggle(val);
        this.onChanged(val);
      })
  }
}

/** 带纯品牌色无底块 22vp 图标（二段式 180° 旋正）的开关行 */
@Component
export struct SettingsToggleRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  @Prop showNewBadge: boolean = false;
  @Prop newBadgeId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onChanged: (on: boolean) => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        VividSpinIcon({
          symbol: this.icon,
          entered: this.entered,
          cardDelay: this.cardDelay,
          glyphSize: 22,
          slotSize: 24,
          danger: false
        })
          .opacity(this.disabled ? 0.45 : 1.0)
      }

      Column({ space: 3 }) {
        if (this.showNewBadge) {
          Row({ space: 5 }) {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            SettingsNewBadge({ badgeId: this.newBadgeId })
          }
          .width('100%')
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
        }
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)
      .opacity(this.disabled ? 0.45 : 1.0)

      SettingsSwitch({
        isOn: this.isOn,
        disabled: this.disabled,
        onChanged: (val: boolean) => {
          this.onChanged(val);
        }
      })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
  }
}

/** 左侧点击进入二级页、右侧独立开关的双热区设置行 */
@Component
export struct SettingsSplitToggleRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  @Prop showNewBadge: boolean = false;
  @Prop newBadgeId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onTap: () => void = () => {};
  onChanged: (on: boolean) => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row() {
      Row({ space: 12 }) {
        if (this.icon !== undefined) {
          VividSpinIcon({
            symbol: this.icon,
            entered: this.entered,
            cardDelay: this.cardDelay,
            glyphSize: 22,
            slotSize: 24,
            danger: false
          })
        }

        Column({ space: 3 }) {
          if (this.showNewBadge) {
            Row({ space: 5 }) {
              Text(this.title)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .constraintSize({ minWidth: 0 })
                .flexShrink(1)
              SettingsNewBadge({ badgeId: this.newBadgeId })
            }
            .width('100%')
            .constraintSize({ minWidth: 0 })
            .alignItems(VerticalAlign.Center)
          } else {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
          }
          if (this.subtitle !== '') {
            Text(this.subtitle)
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
              .lineHeight(16)
          }
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.pal.dim2])
      }
      .layoutWeight(1)
      .padding({ left: 14, right: 10, top: 13, bottom: 13 })
      .alignItems(VerticalAlign.Center)
      .opacity(this.disabled ? 0.45 : 1.0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        if (this.disabled) {
          return;
        }
        Haptics.tap();
        this.onTap();
      })

      Row()
        .width(0.8)
        .height(26)
        .backgroundColor(this.pal.line)
        .opacity(this.disabled ? 0.45 : 1.0)

      Row() {
        SettingsSwitch({
          isOn: this.isOn,
          disabled: this.disabled,
          onChanged: (val: boolean) => {
            this.onChanged(val);
          }
        })
      }
      .padding({ left: 12, right: 14, top: 11, bottom: 11 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 可排序 + 幂等开关行（用于信息面板标签页、我的页显示模块等排序列表）：
 * 配合稳定 ForEach key 使用，仅通过 @Prop 更新开关与上下移动态，绝不销毁重建内部 Toggle。
 */
@Component
export struct SettingsReorderToggleRow {
  @Prop icon?: Resource = undefined;
  @Prop svgIcon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  @Prop showMoveArrows: boolean = false;
  @Prop canMoveUp: boolean = false;
  @Prop canMoveDown: boolean = false;
  @Prop pillSurface: boolean = false;
  @Prop showNewBadge: boolean = false;
  @Prop newBadgeId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onMoveUp: () => void = () => {};
  onMoveDown: () => void = () => {};
  onChanged: (on: boolean) => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 10 }) {
      if (this.svgIcon !== undefined || this.icon !== undefined) {
        VividSpinIcon({
          symbol: this.icon !== undefined ? this.icon : $r('sys.symbol.star'),
          svgIcon: this.svgIcon,
          entered: this.entered,
          cardDelay: this.cardDelay,
          glyphSize: 22,
          slotSize: 24,
          danger: false
        })
          .opacity(this.disabled ? 0.45 : 1.0)
      }

      Column({ space: 2 }) {
        if (this.showNewBadge) {
          Row({ space: 5 }) {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            SettingsNewBadge({ badgeId: this.newBadgeId })
          }
          .width('100%')
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
        } else {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
        }
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)
      .opacity(this.disabled ? 0.45 : 1.0)

      if (this.showMoveArrows) {
        SymbolGlyph($r('sys.symbol.chevron_up'))
          .fontSize(16)
          .maxFontScale(1.15)
          .fontColor([this.canMoveUp ? this.pal.dim : this.pal.line])
          .padding(6)
          .opacity(this.disabled ? 0.45 : 1.0)
          .onClick(() => {
            if (!this.disabled && this.canMoveUp) {
              Haptics.tick();
              this.onMoveUp();
            }
          })
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(16)
          .maxFontScale(1.15)
          .fontColor([this.canMoveDown ? this.pal.dim : this.pal.line])
          .padding(6)
          .opacity(this.disabled ? 0.45 : 1.0)
          .onClick(() => {
            if (!this.disabled && this.canMoveDown) {
              Haptics.tick();
              this.onMoveDown();
            }
          })
      }

      SettingsSwitch({
        isOn: this.isOn,
        disabled: this.disabled,
        onChanged: (val: boolean) => {
          this.onChanged(val);
        }
      })
    }
    .width('100%')
    .padding(this.pillSurface
      ? { left: 14, right: 12, top: 9, bottom: 9 }
      : { left: 14, right: 14, top: 11, bottom: 11 })
    .borderRadius(this.pillSurface ? Tokens.rMd : 0)
    .backgroundColor(this.pillSurface ? this.pal.surface2 : Color.Transparent)
    .alignItems(VerticalAlign.Center)
  }
}

/** 跨页联动提示/状态横幅卡片（可选右侧快捷操作胶囊，支持瀑布绽放与二段 180° 旋正图标） */
@Component
export struct SettingsBannerCard {
  @Prop icon: Resource = $r('sys.symbol.info_circle');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop actionLabel: string = '';
  @Prop warn: boolean = false;
  @Prop entered: boolean = true;
  @Prop distanceVp: number = -1;
  @Prop cardDelay: number = -1;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  onAction: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private useBloom(): boolean {
    return this.distanceVp >= 0 && Motion.isFlagship(this.motionMode);
  }

  private resolvedCardDelay(): number {
    if (this.cardDelay >= 0) {
      return this.cardDelay;
    }
    if (this.distanceVp >= 0) {
      return Motion.bloomDelayByDistance(this.distanceVp, this.baseDelay, this.animationSpeed);
    }
    return 0;
  }

  build() {
    Row({ space: 10 }) {
      VividSpinIcon({
        symbol: this.icon,
        entered: this.entered,
        cardDelay: this.resolvedCardDelay(),
        glyphSize: 20,
        slotSize: 22,
        customColor: this.warn ? this.pal.warn : ''
      })

      Column({ space: 3 }) {
        if (this.title !== '') {
          Text(this.title)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
        }
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16.5)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.actionLabel !== '') {
        Text(this.actionLabel)
          .fontSize(11.5)
          .maxFontScale(1.2)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accentInk)
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.warn ? this.pal.warn : this.pal.accent)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
    .border(this.warn
      ? (settingsBoxLayout(this.playerInfoBoxStyle, this.winWidthVp).fullBleedHairline
        ? { width: { top: 0.75, bottom: 0.75 }, color: this.pal.warn }
        : { width: 1, color: this.pal.warn })
      : settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
    .alignItems(VerticalAlign.Center)
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay, this.animationSpeed)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay, this.animationSpeed)
      : null)
  }
}

/**
 * 响应式设置芯片 / 选项配色解析器（通过入参显式读取 `themeDark` / `pureBlackDark` / `accentRev`
 * 保证 ArkUI 细粒度依赖追踪在深浅色、纯黑 OLED 与自定义强调色切换时实时重绘）。
 */
export function settingsReactiveToken(
  tokenColor: string,
  themeDark: boolean,
  pureBlackDark: boolean,
  accentRev: number
): string {
  return (themeDark || !themeDark) && (pureBlackDark || !pureBlackDark) && accentRev >= 0
    ? tokenColor
    : tokenColor;
}

export function settingsReactiveChipBg(
  selected: boolean,
  themeDark: boolean,
  pureBlackDark: boolean,
  accentRev: number
): string {
  return settingsReactiveToken(selected ? Tokens.accent : Tokens.surface2, themeDark, pureBlackDark, accentRev);
}

export function settingsReactiveChipFg(
  selected: boolean,
  themeDark: boolean,
  pureBlackDark: boolean,
  accentRev: number,
  dimInactive: boolean = false
): string {
  return settingsReactiveToken(
    selected ? Tokens.accentInk : (dimInactive ? Tokens.dim : Tokens.fg),
    themeDark,
    pureBlackDark,
    accentRev
  );
}

export function settingsReactiveOptionLabelColor(
  selected: boolean,
  themeDark: boolean,
  pureBlackDark: boolean,
  accentRev: number
): string {
  return settingsReactiveToken(selected ? Tokens.accent : Tokens.fg, themeDark, pureBlackDark, accentRev);
}

export function settingsReactiveOptionBg(
  selected: boolean,
  themeDark: boolean,
  pureBlackDark: boolean,
  accentRev: number,
  transparentInactive: boolean = false
): ResourceColor {
  if ((themeDark || !themeDark) && (pureBlackDark || !pureBlackDark) && accentRev >= 0) {
    return selected ? Tokens.accentSoft : (transparentInactive ? Color.Transparent : Tokens.surface2);
  }
  return transparentInactive ? Color.Transparent : Tokens.surface2;
}

/**
 * 锚点液态玻璃多选一下拉卡内容（用于 bindPopup + springSnappy 轻弹 + 勾选形变 + 刻度触感）。
 */
@Component
export struct AnchorPopupOptions {
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private labelColor(selected: boolean): string {
    return settingsReactiveOptionLabelColor(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private descColor(): string {
    return settingsReactiveToken(Tokens.dim2, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private rowBg(selected: boolean): ResourceColor {
    return settingsReactiveOptionBg(selected, this.themeDark, this.pureBlackDark, this.accentRev, true);
  }

  private checkColor(): string {
    return settingsReactiveToken(Tokens.accent, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  build() {
    Column({ space: 4 }) {
      ForEach(this.options, (opt: PickOption) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.labelColor(this.selectedId === opt.id))
            if (opt.desc !== undefined && opt.desc !== '') {
              Text(opt.desc)
                .fontSize(11)
                .fontColor(this.descColor())
                .maxLines(2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.selectedId === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([this.checkColor()])
              .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.rowBg(this.selectedId === opt.id))
        .accessibilityText(opt.label + (this.selectedId === opt.id ? '，已选中' : ''))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.onPick(opt.id);
        })
      }, (opt: PickOption) => opt.id)
    }
    .width(236)
    .padding(6)
  }
}

/** 通用底部单选列表半模态内容 */
@Component
export struct OptionSheetContent {
  @Prop title: string = '';
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private titleColor(): string {
    return settingsReactiveToken(Tokens.fg, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private rowLabelColor(selected: boolean): string {
    return settingsReactiveOptionLabelColor(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private rowDescColor(): string {
    return settingsReactiveToken(Tokens.dim2, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private rowBgColor(selected: boolean): ResourceColor {
    return settingsReactiveOptionBg(selected, this.themeDark, this.pureBlackDark, this.accentRev, false);
  }

  private checkIconColor(): string {
    return settingsReactiveToken(Tokens.accent, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  build() {
    Column({ space: 8 }) {
      Text(this.title)
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.titleColor())
        .width('100%')
        .padding({ left: 4, bottom: 6 })

      Scroll() {
        Column({ space: 8 }) {
          ForEach(this.options, (opt: PickOption) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.rowLabelColor(this.selectedId === opt.id))
                if (opt.desc !== undefined && opt.desc !== '') {
                  Text(opt.desc)
                    .fontSize(11.5)
                    .fontColor(this.rowDescColor())
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.selectedId === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.checkIconColor()])
                  .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.rowBgColor(this.selectedId === opt.id))
            .accessibilityText(opt.label + (this.selectedId === opt.id ? '，已选中' : ''))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onPick(opt.id);
            })
          }, (opt: PickOption) => opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 480 })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }
}

/**
 * 通用响应式胶囊单选行组件（替代多参 @Builder 按值传递导致的选中态冻结与无法切回初始项缺陷）：
 * 通过 @Prop 响应式同步 selectedId 与 subtitle，并绑定深浅色与强调色 revision，
 * 确保点按特效、选中态高亮、外部模板/重置联动与重新选中初始项全链路即时生效。
 */
@Component
export struct SettingsChipSelectorRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  @Prop idPrefix: string = '';
  @Prop showNewBadge: boolean = false;
  @Prop newBadgeId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onPick: (id: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  private resolvedChipId(optId: string): string {
    return this.idPrefix !== '' ? (this.idPrefix + '_' + optId) : ('chip_' + optId);
  }

  private chipBgColor(selected: boolean): string {
    return settingsReactiveChipBg(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private chipFgColor(selected: boolean): string {
    return settingsReactiveChipFg(selected, this.themeDark, this.pureBlackDark, this.accentRev, false);
  }

  private titleColor(): string {
    return settingsReactiveToken(Tokens.fg, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private subtitleColor(): string {
    return settingsReactiveToken(Tokens.dim2, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  build() {
    Column({ space: 7 }) {
      Row({ space: 12 }) {
        if (this.icon !== undefined) {
          VividSpinIcon({
            symbol: this.icon,
            entered: this.entered,
            cardDelay: this.cardDelay,
            glyphSize: 22,
            slotSize: 24,
            danger: false
          })
        }

        Column({ space: 2 }) {
          if (this.showNewBadge) {
            Row({ space: 5 }) {
              Text(this.title)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.titleColor())
                .constraintSize({ minWidth: 0 })
                .flexShrink(1)
              SettingsNewBadge({ badgeId: this.newBadgeId })
            }
            .width('100%')
            .constraintSize({ minWidth: 0 })
            .alignItems(VerticalAlign.Center)
          } else {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.titleColor())
          }
          if (this.subtitle !== '') {
            Text(this.subtitle)
              .fontSize(11.5)
              .fontColor(this.subtitleColor())
              .lineHeight(16)
          }
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.options, (opt: PickOption) => {
          Text(opt.label)
            .id(this.resolvedChipId(opt.id))
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.chipFgColor(this.selectedId === opt.id))
            .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
            .margin({ right: 8, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipBgColor(this.selectedId === opt.id))
            .animation(Motion.flagshipSnappy(0, this.animationSpeed))
            .accessibilityText(opt.label + (this.selectedId === opt.id ? '，已选中' : ''))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              if (this.selectedId === opt.id) {
                return;
              }
              Haptics.tick();
              this.onPick(opt.id);
            })
        }, (opt: PickOption) => this.resolvedChipId(opt.id))
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 6 })
  }
}

/**
 * 设置页底栏/顶栏预览画布共用的「动态新动态角标」示例徽标（跨外观设置、高级视觉与导航栏自定义复用，消除重复模板）：
 * - 默认 'off' 态不渲染，'dot' 渲染精简红点，'count' 渲染示例数字 '3'。
 */
@Component
export struct DockDynamicPreviewBadge {
  @Prop mode: string = DOCK_DYNAMIC_BADGE_OFF;
  @Prop dotSize: number = 5.5;
  @Prop countFontSize: number = 7;
  @Prop countMinWidth: number = 11;
  @Prop countPadH: number = 2.5;
  @Prop dotOffsetX: number = 3;
  @Prop dotOffsetY: number = -1.5;
  @Prop countOffsetX: number = 6;
  @Prop countOffsetY: number = -4;

  build() {
    if (normalizeDockDynamicBadgeMode(this.mode) !== DOCK_DYNAMIC_BADGE_OFF) {
      if (normalizeDockDynamicBadgeMode(this.mode) === DOCK_DYNAMIC_BADGE_DOT) {
        Row()
          .width(this.dotSize)
          .height(this.dotSize)
          .borderRadius(this.dotSize / 2)
          .backgroundColor('#EF4444')
          .offset({ x: this.dotOffsetX, y: this.dotOffsetY })
          .hitTestBehavior(HitTestMode.None)
      } else {
        Text('3')
          .fontSize(this.countFontSize)
          .maxFontScale(1.05)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: this.countMinWidth })
          .padding({ left: this.countPadH, right: this.countPadH, top: 0.5, bottom: 0.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#EF4444')
          .offset({ x: this.countOffsetX, y: this.countOffsetY })
          .hitTestBehavior(HitTestMode.None)
      }
    }
  }
}

export function qualityShortName(qn: number): string {
  if (qn === 127) {
    return '8K';
  }
  if (qn === 126) {
    return '杜比视界';
  }
  if (qn === 125) {
    return 'HDR';
  }
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 74) {
    return '720P60';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return '不指定';
}

export function cardContainerBg(hdsOn: boolean, pal?: ThemePalette): string {
  return Mat.cardBg(hdsOn, pal);
}

/** 搜索定位高亮卡片边框（命中锚点时突出品牌色轮廓，未命中时回落标准卡片描边） */
export function settingsCardBorder(hdsOn: boolean, highlighted: boolean, pal?: ThemePalette): BorderOptions {
  if (highlighted) {
    return { width: 1.5, color: pal !== undefined ? pal.accent : Tokens.accent };
  }
  return Mat.cardBorder(hdsOn, pal);
}

/** 全站设置页容器排版规格（统一适配默认圆角卡片式与全局官方接续式） */
export function settingsBoxLayout(style: string, winWidthVp: number): SettingsBoxLayout {
  return resolveSettingsBoxLayout(
    style,
    winWidthVp,
    resolvePagePad(winWidthVp),
    resolveReadingMaxWidth(winWidthVp)
  );
}

export function settingsPageOuterPadH(style: string, winWidthVp: number): number {
  return settingsBoxLayout(style, winWidthVp).outerPadH;
}

export function settingsGroupRadius(style: string, winWidthVp: number): number {
  return settingsBoxLayout(style, winWidthVp).groupRadius;
}

export function settingsInnerCardRadius(style: string, winWidthVp: number): number {
  return settingsBoxLayout(style, winWidthVp).innerCardRadius;
}

export function settingsFootnotePadH(style: string, winWidthVp: number): number {
  return settingsBoxLayout(style, winWidthVp).footnotePadH;
}

/** 独立行（如 SlidingSegment / 独立操作条）在通栏无外边距态下的水平补齐内边距 */
export function settingsInsetRowPadH(style: string, winWidthVp: number): number {
  return settingsBoxLayout(style, winWidthVp).fullBleedHairline ? resolvePagePad(winWidthVp) : 0;
}

export function settingsGroupGap(style: string, cardGap: number = 9): number {
  return isContinuousPlayerInfoBox(style) ? 8 : cardGap;
}

export function settingsGroupBg(
  style: string,
  hdsOn: boolean,
  themeDark: boolean,
  pureBlackDark?: boolean,
  pal?: ThemePalette
): ResourceColor {
  if (!isContinuousPlayerInfoBox(style)) {
    return Mat.cardBg(hdsOn, pal);
  }
  if (!themeDark) {
    return pal !== undefined ? pal.surface : Tokens.surface;
  }
  const pure: boolean = pureBlackDark !== undefined
    ? pureBlackDark
    : (pal !== undefined ? pal.pureBlackDark : Tokens.pureBlackDark);
  if (pure) {
    return '#000000';
  }
  return pal !== undefined ? pal.surface : Tokens.surface;
}

export function settingsGroupBorder(
  style: string,
  hdsOn: boolean,
  highlighted: boolean,
  winWidthVp: number,
  pal?: ThemePalette
): BorderOptions {
  if (highlighted) {
    return { width: 1.5, color: pal !== undefined ? pal.accent : Tokens.accent };
  }
  const box: SettingsBoxLayout = settingsBoxLayout(style, winWidthVp);
  if (!box.continuous) {
    return Mat.cardBorder(hdsOn, pal);
  }
  const lineColor: string = pal !== undefined ? pal.lineSoft : Tokens.lineSoft;
  if (box.fullBleedHairline) {
    return { width: { top: 0.5, bottom: 0.5 }, color: lineColor };
  }
  return { width: 0.5, color: lineColor };
}

export function settingsGroupShadow(
  style: string,
  hdsOn: boolean,
  pal?: ThemePalette
): ShadowOptions | undefined {
  if (isContinuousPlayerInfoBox(style)) {
    return undefined;
  }
  // 采用轻量化 8vp 高斯阴影（比 16vp 减少 75% GPU 采样面积），保留卡片层次感并保障 120Hz 大屏滚屏流畅
  return Mat.feedCardShadow(hdsOn, pal);
}

/** 设置子页底部安全区与悬浮迷你音频条避让留白（统一收口全站设置页，播放音频时自动防止末行被 AudioMiniBar 遮挡） */
@Component
export struct SettingsBottomSpacer {
  @Prop baseExtraVp: number = 24;

  build() {
    SubPageBottomSpacer({ baseExtraVp: this.baseExtraVp })
  }
}
