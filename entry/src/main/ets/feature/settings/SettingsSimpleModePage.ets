import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import {
  ALL_SIMPLE_MINE_ITEMS,
  ALL_SIMPLE_SETTINGS_ITEMS,
  AppSettings,
  DEFAULT_SIMPLE_MINE_ITEMS,
  DEFAULT_SIMPLE_SETTINGS_ITEMS,
  PrefsStore
} from '../../core/storage/PrefsStore';
import {
  SIMPLE_MINE_GROUPS,
  SIMPLE_SETTINGS_GROUPS,
  SimpleGroupSpec,
  SimpleItemSpec
} from './SettingsRegistry';
import {
  hasUnseenNewBadgeForParent,
  isSettingNewBadgeActive
} from './SettingsNewBadgeCatalog';
import { mineModuleTitle, simpleMineIdToModuleId } from '../mine/MineModulesConfig';
import { mineShortcutTitle, simpleMineIdToShortcutId } from '../mine/MineShortcutsConfig';
import {
  SettingsBannerCard,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsInsetRowPadH
} from './SettingsWidgets';

const SIMPLE_CONFIG_TABS: SegmentOption[] = [
  { id: 'settings', label: '设置页项目' },
  { id: 'mine', label: '我的页项目' }
];

/**
 * 简洁模式显示项自定义页：
 * - 统一复用 SettingsRegistry.ets 中的 SIMPLE_SETTINGS_GROUPS / SIMPLE_MINE_GROUPS，与一级设置与搜索索引单一真相源；
 * - 补齐 settingsRev 与 onShown 双向热同步；
 * - 在「我的页项目」页签中透明展示与「我的页显示设置」的联动关系，勾选「稍后再看 / 我的收藏 / 消息中心」时自动放行底层总开关，彻底消除“开了却不显示”。
 */
@Component
export struct SettingsSimpleModePage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_simple_mode');
  @Prop initialTab: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink(StorageKeys.SETTINGS_NEW_BADGE_REV) settingsNewBadgeRev: number = 0;

  @State private activeTab: string = 'settings';
  @State private settingsIds: string[] = PrefsStore.settings().simpleSettingsVisibleIds.slice();
  @State private mineIds: string[] = PrefsStore.settings().simpleMineVisibleIds.slice();
  @State private mineShortcuts: string[] = PrefsStore.settings().mineShortcuts.slice();
  @State private mineModules: string[] = PrefsStore.settings().mineModules.slice();
  @State private hideMessageEntry: boolean = PrefsStore.settings().hideMessageEntry;
  @State private entered: boolean = true;
  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    if (this.initialTab === 'mine' || this.initialTab === 'settings') {
      this.activeTab = this.initialTab;
    }
    this.syncFromStore();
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

  private simpleSettingsItemIcon(id: string): Resource {
    if (id === 'appearance') { return $r('sys.symbol.paintpalette'); }
    if (id === 'advanced_visual') { return $r('sys.symbol.sun_max'); }
    if (id === 'app_icon') { return $r('sys.symbol.paintbrush'); }
    if (id === 'desktop_widget') { return $r('sys.symbol.square_grid_2x2'); }
    if (id === 'play_settings') { return $r('sys.symbol.play_fill'); }
    if (id === 'danmaku') { return $r('sys.symbol.message_fill'); }
    if (id === 'gesture') { return $r('sys.symbol.hand_tap'); }
    if (id === 'sponsor') { return $r('sys.symbol.paperplane_fill'); }
    if (id === 'home_feed') { return $r('sys.symbol.house'); }
    if (id === 'dyn_comment') { return $r('sys.symbol.message_on_message'); }
    if (id === 'search_prefs') { return $r('sys.symbol.magnifyingglass'); }
    if (id === 'ai_summary') { return $r('sys.symbol.wand_and_stars'); }
    if (id === 'ai_content_label') { return $r('sys.symbol.bolt_fill'); }
    if (id === 'home_filter') { return $r('sys.symbol.funnel'); }
    if (id === 'dafeiyu') { return $r('sys.symbol.AI_shield'); }
    if (id === 'blacklist') { return $r('sys.symbol.nosign'); }
    if (id === 'webdav') { return $r('sys.symbol.arrow_left_arrow_right'); }
    if (id === 'mine_modules') { return $r('sys.symbol.slider_horizontal_2'); }
    if (id === 'incognito') { return $r('sys.symbol.eye_slash'); }
    if (id === 'open_bili_links') { return $r('sys.symbol.link'); }
    if (id === 'wechat_share_card') { return $r('sys.symbol.message_on_message'); }
    if (id === 'wifi_download') { return $r('sys.symbol.arrow_down_circle'); }
    if (id === 'bg_offline_download') { return $r('sys.symbol.cloud_and_arrow_down'); }
    if (id === 'cache_quality') { return $r('sys.symbol.play_square'); }
    if (id === 'cache_save_gallery') { return $r('sys.symbol.picture_on_square'); }
    if (id === 'offline_play_list') { return $r('sys.symbol.list_bullet'); }
    if (id === 'image_save_location') { return $r('sys.symbol.folder'); }
    if (id === 'quick_fav') { return $r('sys.symbol.star_fill'); }
    if (id === 'exit_confirm') { return $r('sys.symbol.exclamationmark_circle_fill'); }
    if (id === 'clear_cache') { return $r('sys.symbol.trash'); }
    if (id === 'reset_defaults') { return $r('sys.symbol.arrow_counterclockwise'); }
    if (id === 'about') { return $r('sys.symbol.info_circle'); }
    if (id === 'privacy') { return $r('sys.symbol.lock_shield_fill'); }
    if (id === 'feedback') { return $r('sys.symbol.message_fill'); }
    if (id === 'qq_group') { return $r('sys.symbol.person_2'); }
    return $r('sys.symbol.gearshape');
  }

  private simpleMineItemIcon(id: string): Resource {
    if (id === 'mine_profile') { return $r('sys.symbol.person'); }
    if (id === 'mine_message') { return $r('sys.symbol.bell'); }
    if (id === 'mine_history') { return $r('sys.symbol.clock_fill'); }
    if (id === 'mine_history_module') { return $r('sys.symbol.clock'); }
    if (id === 'mine_offline') { return $r('sys.symbol.arrow_down_circle'); }
    if (id === 'mine_ai') { return $r('sys.symbol.wand_and_stars'); }
    if (id === 'mine_notes') { return $r('sys.symbol.square_and_pencil'); }
    if (id === 'mine_watch_later') { return $r('sys.symbol.play_square'); }
    if (id === 'mine_favorites') { return $r('sys.symbol.star_fill'); }
    return $r('sys.symbol.square_grid_2x2');
  }

  private syncFromStore(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.settingsIds = cfg.simpleSettingsVisibleIds.slice();
    this.mineIds = cfg.simpleMineVisibleIds.slice();
    this.mineShortcuts = cfg.mineShortcuts.slice();
    this.mineModules = cfg.mineModules.slice();
    this.hideMessageEntry = cfg.hideMessageEntry;
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private persist(extraMutator?: (c: AppSettings) => void): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.simpleSettingsVisibleIds = this.settingsIds.slice();
    cfg.simpleMineVisibleIds = this.mineIds.slice();
    if (extraMutator !== undefined) {
      extraMutator(cfg);
    }
    PrefsStore.saveSettings(cfg);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    const saved: AppSettings = PrefsStore.settings();
    this.mineShortcuts = saved.mineShortcuts.slice();
    this.mineModules = saved.mineModules.slice();
    this.hideMessageEntry = saved.hideMessageEntry;
  }

  private isSettingsChecked(id: string): boolean {
    return this.settingsIds.indexOf(id) >= 0;
  }

  private isSimpleSettingNewBadge(id: string): boolean {
    if (this.settingsNewBadgeRev < 0) {
      return false;
    }
    const ver: string = AppCtx.appVersion();
    return hasUnseenNewBadgeForParent(id, ver, PrefsStore.getSeenSettingNewBadgeIds()) ||
      isSettingNewBadgeActive(id, ver);
  }

  private isMineChecked(id: string): boolean {
    return this.mineIds.indexOf(id) >= 0;
  }

  private setSettingsChecked(id: string, checked: boolean): void {
    const next: string[] = this.settingsIds.filter((x: string) => x !== id);
    if (checked) {
      next.push(id);
    }
    this.settingsIds = next;
    this.persist();
  }

  private setMineChecked(id: string, checked: boolean): void {
    const next: string[] = this.mineIds.filter((x: string) => x !== id);
    if (checked) {
      next.push(id);
    }
    this.mineIds = next;
    let syncNotice: string = '';
    this.persist((c: AppSettings) => {
      if (!checked) {
        return;
      }
      const modId: string = simpleMineIdToModuleId(id);
      if (modId !== '' && c.mineModules.indexOf(modId) < 0) {
        c.mineModules = c.mineModules.concat([modId]);
        syncNotice = '已同步在「我的页显示设置」开启' + mineModuleTitle(modId) + '模块';
      } else if (id === 'mine_message' && c.hideMessageEntry) {
        c.hideMessageEntry = false;
        syncNotice = '已同步关闭「隐藏消息中心入口」，消息按钮将恢复显示';
      } else {
        const scId: string = simpleMineIdToShortcutId(id);
        if (scId !== '' && c.mineShortcuts.indexOf(scId) < 0) {
          c.mineShortcuts = c.mineShortcuts.concat([scId]);
          syncNotice = '已同步在「我的页显示设置」开启「' + mineShortcutTitle(scId) + '」快捷入口';
        }
      }
    });
    if (syncNotice !== '') {
      Toast.ok(syncNotice);
    }
  }

  private mineItemDynamicSubtitle(item: SimpleItemSpec): string {
    if (item.id === 'mine_message' && this.hideMessageEntry) {
      return '当前已在「我的页显示设置」隐藏消息中心入口；重新开启此处将同步恢复显示';
    }
    const modId: string = simpleMineIdToModuleId(item.id);
    if (modId !== '' && this.mineModules.indexOf(modId) < 0) {
      return '当前「' + mineModuleTitle(modId) + '」在「我的页显示设置」处于关闭状态；重新开启此处将同步启用';
    }
    const scId: string = simpleMineIdToShortcutId(item.id);
    if (scId !== '' && this.mineShortcuts.indexOf(scId) < 0) {
      return '当前「' + mineShortcutTitle(scId) + '」已在「我的页显示设置」顶部快捷入口关闭；重新开启此处将同步启用';
    }
    return item.subtitle ?? '';
  }

  private selectAllCurrent(): void {
    Haptics.tick();
    if (this.activeTab === 'settings') {
      this.settingsIds = ALL_SIMPLE_SETTINGS_ITEMS.slice();
    } else {
      this.mineIds = ALL_SIMPLE_MINE_ITEMS.slice();
    }
    this.persist();
    Toast.info(this.activeTab === 'settings' ? '已全选设置页显示项' : '已全选「我的」页显示项');
  }

  private resetDefaultCurrent(): void {
    Haptics.tick();
    if (this.activeTab === 'settings') {
      this.settingsIds = DEFAULT_SIMPLE_SETTINGS_ITEMS.slice();
    } else {
      this.mineIds = DEFAULT_SIMPLE_MINE_ITEMS.slice();
    }
    this.persist();
    Toast.info(this.activeTab === 'settings' ? '已恢复设置页默认简洁项' : '已恢复「我的」页默认显示项');
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '简洁模式显示项',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            Row({ space: 8 }) {
              SlidingSegment({
                options: SIMPLE_CONFIG_TABS,
                selected: this.activeTab,
                compact: true,
                onSelect: (id: string) => {
                  this.activeTab = id;
                }
              })
                .layoutWeight(1)

              Text('全选')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  this.selectAllCurrent();
                })

              Text('恢复默认')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .onClick(() => {
                  this.resetDefaultCurrent();
                })
            }
            .width('100%')
            .padding({
              left: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)
            })
            .alignItems(VerticalAlign.Center)

            Text(this.simpleSettingsMode
              ? (this.activeTab === 'settings'
                ? ('已选 ' + this.settingsIds.length + ' / ' + ALL_SIMPLE_SETTINGS_ITEMS.length + ' 项 · 取消勾选仅隐藏设置入口，原有参数继续生效；设置页底部可随时切回「完整模式」。')
                : ('已选 ' + this.mineIds.length + ' / ' + ALL_SIMPLE_MINE_ITEMS.length + ' 项 · 仅在简洁模式下按勾选精简「我的」页元素，不影响已有数据。'))
              : (this.activeTab === 'settings'
                ? ('当前处于完整模式（可在设置页底部一键切至「简洁模式」生效）· 已选 ' + this.settingsIds.length + ' / ' + ALL_SIMPLE_SETTINGS_ITEMS.length + ' 项。')
                : ('当前处于完整模式（可在设置页底部一键切至「简洁模式」生效）· 已选 ' + this.mineIds.length + ' / ' + ALL_SIMPLE_MINE_ITEMS.length + ' 项。')))
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .width('100%')
              .padding({
                left: Math.max(4, settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)),
                right: Math.max(4, settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp))
              })

            if (this.activeTab === 'mine') {
              SettingsBannerCard({
                icon: $r('sys.symbol.info_circle'),
                title: '与「我的页显示设置」的联动规则',
                subtitle: '顶部快捷按钮增删排序、底部模块排序与扩展模块均在「我的页显示设置」管理；此处重新勾选消息中心、快捷入口或历史记录/稍后再看/收藏时，将自动同步放行对应总开关。',
                actionLabel: '显示设置',
                entered: this.entered,
                distanceVp: this.cardDist('b_mine_rule', 40),
                onAction: () => {
                  this.stack.pushPathByName('settings_mine_display', null);
                }
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('b_mine_rule', n); })
            }

            if (this.activeTab === 'settings') {
              ForEach(SIMPLE_SETTINGS_GROUPS, (grp: SimpleGroupSpec, gIdx: number) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({
                    label: grp.title,
                    entered: this.entered,
                    distanceVp: this.cardDist('g_ss_' + gIdx, 60 + gIdx * 160)
                  })
                    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ss_' + gIdx, n); })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        icon: this.simpleSettingsItemIcon(item.id),
                        title: item.title,
                        subtitle: item.subtitle ?? '',
                        isOn: this.isSettingsChecked(item.id),
                        showNewBadge: this.isSimpleSettingNewBadge(item.id),
                        newBadgeId: 'settings_new_badge_simple_item_' + item.id,
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_ss_' + gIdx, 100 + gIdx * 160),
                        onChanged: (v: boolean) => {
                          this.setSettingsChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'ss_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                  .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
                  .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
                  .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
                  .clip(true)
                  .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ss_' + gIdx, 100 + gIdx * 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .scale({
                    x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                    y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                    centerY: this.wave.scaleCenterY('c_ss_' + gIdx)
                  })
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomTransformAnimByDist(this.cardDist('c_ss_' + gIdx, 100 + gIdx * 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_ss_' + gIdx, n); })
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'ssg_' + grp.title)
            } else {
              ForEach(SIMPLE_MINE_GROUPS, (grp: SimpleGroupSpec, gIdx: number) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({
                    label: grp.title,
                    entered: this.entered,
                    distanceVp: this.cardDist('g_sm_' + gIdx, 120 + gIdx * 160)
                  })
                    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_sm_' + gIdx, n); })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        icon: this.simpleMineItemIcon(item.id),
                        title: item.title,
                        subtitle: this.mineItemDynamicSubtitle(item),
                        isOn: this.isMineChecked(item.id),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('c_sm_' + gIdx, 160 + gIdx * 160),
                        onChanged: (v: boolean) => {
                          this.setMineChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'sm_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                  .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
                  .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
                  .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
                  .clip(true)
                  .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomOpacityAnimByDist(this.cardDist('c_sm_' + gIdx, 160 + gIdx * 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .scale({
                    x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                    y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                    centerY: this.wave.scaleCenterY('c_sm_' + gIdx)
                  })
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomTransformAnimByDist(this.cardDist('c_sm_' + gIdx, 160 + gIdx * 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_sm_' + gIdx, n); })
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'smg_' + grp.title)
            }

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp) })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .onScrollStop(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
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
    .backgroundColor(Tokens.bg)
  }
}
