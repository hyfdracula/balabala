import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  DEFAULT_SEARCH_LANDING_ORDER,
  isDefaultSearchLandingOrder,
  moveSearchLandingSection,
  normalizeSearchLandingOrder,
  SEARCH_SECTION_DISCOVER,
  SEARCH_SECTION_HOT,
  SearchLandingSectionId,
  searchLandingSectionDesc,
  searchLandingSectionTitle
} from '../search/SearchLandingConfig';
import { SearchLandingOrderRow, searchLandingSectionIcon } from '../search/SearchLandingOrderSheet';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

/**
 * 搜索与发现设置二级页：
 * 收敛原本平铺在一级设置页的搜索主页净化、直达搜索、历史与联想建议开关。
 */
@Component
export struct SettingsSearchPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_search');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private currentLandingOrder(): SearchLandingSectionId[] {
    return normalizeSearchLandingOrder(this.cfg.searchLandingOrder);
  }

  private landingOrderIndexOf(secId: SearchLandingSectionId): number {
    return this.currentLandingOrder().indexOf(secId);
  }

  private isLandingSectionHidden(secId: SearchLandingSectionId): boolean {
    if (secId === SEARCH_SECTION_DISCOVER) {
      return this.cfg.hideSearchDiscover;
    }
    if (secId === SEARCH_SECTION_HOT) {
      return this.cfg.hideSearchHot;
    }
    return false;
  }

  private landingOrderSubtitle(secId: SearchLandingSectionId): string {
    if (secId === SEARCH_SECTION_DISCOVER && this.cfg.hideSearchDiscover) {
      return '当前已隐藏，关闭下方「关闭搜索『搜索发现』」后按此位置展示';
    }
    if (secId === SEARCH_SECTION_HOT && this.cfg.hideSearchHot) {
      return '当前已隐藏，关闭下方「关闭搜索『B 站热搜』」后按此位置展示';
    }
    return searchLandingSectionDesc(secId);
  }

  private moveLandingSection(secId: SearchLandingSectionId, delta: number): void {
    this.save((c: AppSettings) => {
      c.searchLandingOrder = moveSearchLandingSection(c.searchLandingOrder, secId, delta);
    });
  }

  private resetLandingOrder(): void {
    Haptics.tick();
    if (isDefaultSearchLandingOrder(this.cfg.searchLandingOrder)) {
      Toast.info('当前已是默认板块顺序');
      return;
    }
    this.save((c: AppSettings) => {
      c.searchLandingOrder = DEFAULT_SEARCH_LANDING_ORDER.slice();
    });
    Toast.ok('已恢复默认搜索页板块顺序');
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '搜索与发现',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            Column({ space: 10 }) {
              Row() {
                SettingsGroupTitle({
                  label: '搜索主页板块排序',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_s_order', 0)
                })
                  .layoutWeight(1)
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_s_order', n); })

                Text('恢复默认')
                  .id('settings_search_order_reset_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .opacity((this.useBloom() ? (this.entered ? 1 : 0) : 1) *
                    (isDefaultSearchLandingOrder(this.cfg.searchLandingOrder) ? 0.52 : 1.0))
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomOpacityAnimByDist(this.cardDist('g_s_order', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.resetLandingOrder();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column() {
                ForEach(this.currentLandingOrder(), (secId: SearchLandingSectionId) => {
                  if (this.landingOrderIndexOf(secId) > 0) {
                    SettingsDivider()
                  }
                  SearchLandingOrderRow({
                    icon: searchLandingSectionIcon(secId),
                    title: searchLandingSectionTitle(secId),
                    subtitle: this.landingOrderSubtitle(secId),
                    rank: this.landingOrderIndexOf(secId) + 1,
                    hiddenTag: this.isLandingSectionHidden(secId),
                    canMoveUp: this.landingOrderIndexOf(secId) > 0,
                    canMoveDown: this.landingOrderIndexOf(secId) >= 0 &&
                      this.landingOrderIndexOf(secId) < this.currentLandingOrder().length - 1,
                    upBtnId: 'settings_search_order_up_' + secId,
                    downBtnId: 'settings_search_order_down_' + secId,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_s_order', 40),
                    onMoveUp: () => {
                      this.moveLandingSection(secId, -1);
                    },
                    onMoveDown: () => {
                      this.moveLandingSection(secId, 1);
                    }
                  })
                    .id('settings_search_order_row_' + secId)
                }, (secId: SearchLandingSectionId) => 'sso_stable_' + secId)
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'search_order', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_order', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_s_order')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_order', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_s_order', n); })
            }
            .width('100%')
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('search_order', n); })

            SettingsGroupTitle({
              label: '搜索主页净化',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_disp', 220)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_s_disp', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '关闭搜索「搜索发现」',
                subtitle: '开启后搜索主页不再展示「搜索发现」推荐词',
                isOn: this.cfg.hideSearchDiscover,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_disp', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.hideSearchDiscover = v; });
                  Toast.ok(v ? '已关闭搜索发现' : '已开启搜索发现');
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.flame_fill'),
                title: '关闭搜索「B 站热搜」',
                subtitle: '开启后搜索主页不再展示「B 站热搜」榜单',
                isOn: this.cfg.hideSearchHot,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_disp', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.hideSearchHot = v; });
                  Toast.ok(v ? '已关闭 B 站热搜' : '已开启 B 站热搜');
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'search_display', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_disp', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_disp')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_disp', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_s_disp', n);
              this.recordAnchor('search_display', n);
            })

            SettingsGroupTitle({
              label: '搜索交互与记录',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_behav', 420)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_s_behav', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索按钮直达搜索页',
                subtitle: '点击底部悬浮搜索钮时直接跳转独立搜索页',
                isOn: this.cfg.searchBtnDirect,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_behav', 460),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.searchBtnDirect = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.clock'),
                title: '记录搜索历史',
                subtitle: '关闭后执行搜索不再将关键词写入本机搜索记录',
                isOn: this.cfg.recordSearchHistory,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_behav', 460),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.recordSearchHistory = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '显示搜索建议',
                subtitle: '输入关键词时实时展示 B 站联想词补全列表',
                isOn: this.cfg.showSearchSuggest,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_behav', 460),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showSearchSuggest = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'search_behavior', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_behav', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_behav')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_behav', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_s_behav', n);
              this.recordAnchor('search_behavior', n);
            })

            SettingsGroupTitle({
              label: '相关设置',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_rel', 620)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_s_rel', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.sun_max'),
                title: '搜索结果页沉浸效果',
                subtitle: '功耗相关视觉选项已统一收纳至「高级视觉与光感」',
                valueText: this.cfg.searchResultImmersive ? '已开启' : '已关闭',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_rel', 660),
                onTap: () => {
                  this.stack.pushPathByName('settings_advanced_visual', makeSettingsAnchorParam('blur'));
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_rel', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_rel')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_rel', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_s_rel', n); })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .backgroundColor(this.pal.bg)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .onScrollStop(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
