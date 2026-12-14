import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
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
import { mineShortcutTitle, simpleMineIdToShortcutId } from '../mine/MineShortcutsConfig';
import {
  SettingsBannerCard,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow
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
  @Prop initialTab: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private activeTab: string = 'settings';
  @State private settingsIds: string[] = PrefsStore.settings().simpleSettingsVisibleIds.slice();
  @State private mineIds: string[] = PrefsStore.settings().simpleMineVisibleIds.slice();
  @State private mineShortcuts: string[] = PrefsStore.settings().mineShortcuts.slice();
  @State private mineModules: string[] = PrefsStore.settings().mineModules.slice();
  @State private hideMessageEntry: boolean = PrefsStore.settings().hideMessageEntry;

  private lastRev: number = -1;

  aboutToAppear(): void {
    if (this.initialTab === 'mine' || this.initialTab === 'settings') {
      this.activeTab = this.initialTab;
    }
    this.syncFromStore();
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
      if (id === 'mine_watch_later' && c.mineModules.indexOf('watch_later') < 0) {
        c.mineModules = c.mineModules.concat(['watch_later']);
        syncNotice = '已同步在「我的页显示设置」开启稍后再看模块';
      } else if (id === 'mine_favorites' && c.mineModules.indexOf('favorites') < 0) {
        c.mineModules = c.mineModules.concat(['favorites']);
        syncNotice = '已同步在「我的页显示设置」开启我的收藏模块';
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
    if (item.id === 'mine_watch_later' && this.mineModules.indexOf('watch_later') < 0) {
      return '当前「稍后再看」在「我的页显示设置」处于关闭状态；重新开启此处将同步启用';
    }
    if (item.id === 'mine_favorites' && this.mineModules.indexOf('favorites') < 0) {
      return '当前「我的收藏」在「我的页显示设置」处于关闭状态；重新开启此处将同步启用';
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
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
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
            .alignItems(VerticalAlign.Center)

            Text(this.simpleSettingsMode
              ? (this.activeTab === 'settings'
                ? ('已选 ' + this.settingsIds.length + ' / ' + ALL_SIMPLE_SETTINGS_ITEMS.length + ' 项 · 取消勾选仅隐藏设置入口，原有参数继续生效；「显示模式」始终保留。')
                : ('已选 ' + this.mineIds.length + ' / ' + ALL_SIMPLE_MINE_ITEMS.length + ' 项 · 仅在简洁模式下按勾选精简「我的」页元素，不影响已有数据。'))
              : (this.activeTab === 'settings'
                ? ('简洁模式未开启（返回设置页底部开启后生效）· 已选 ' + this.settingsIds.length + ' / ' + ALL_SIMPLE_SETTINGS_ITEMS.length + ' 项。')
                : ('简洁模式未开启（返回设置页底部开启后生效）· 已选 ' + this.mineIds.length + ' / ' + ALL_SIMPLE_MINE_ITEMS.length + ' 项。')))
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .width('100%')
              .padding({ left: 4, right: 4 })

            if (this.activeTab === 'mine') {
              SettingsBannerCard({
                icon: $r('sys.symbol.info_circle'),
                title: '与「我的页显示设置」的联动规则',
                subtitle: '顶部快捷按钮增删排序、底部模块排序与扩展模块均在「我的页显示设置」管理；此处重新勾选消息中心、快捷入口或稍后再看/收藏时，将自动同步放行对应总开关。',
                actionLabel: '显示设置',
                onAction: () => {
                  this.stack.pushPathByName('settings_mine_display', null);
                }
              })
            }

            if (this.activeTab === 'settings') {
              ForEach(SIMPLE_SETTINGS_GROUPS, (grp: SimpleGroupSpec) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({ label: grp.title })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        title: item.title,
                        subtitle: item.subtitle ?? '',
                        isOn: this.isSettingsChecked(item.id),
                        onChanged: (v: boolean) => {
                          this.setSettingsChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'ss_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(Tokens.rLg)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clip(true)
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'ssg_' + grp.title)
            } else {
              ForEach(SIMPLE_MINE_GROUPS, (grp: SimpleGroupSpec) => {
                Column({ space: 6 }) {
                  SettingsGroupTitle({ label: grp.title })
                  Column() {
                    ForEach(grp.items, (item: SimpleItemSpec, idx: number) => {
                      if (idx > 0) {
                        SettingsDivider()
                      }
                      SettingsToggleRow({
                        title: item.title,
                        subtitle: this.mineItemDynamicSubtitle(item),
                        isOn: this.isMineChecked(item.id),
                        onChanged: (v: boolean) => {
                          this.setMineChecked(item.id, v);
                        }
                      })
                    }, (item: SimpleItemSpec) => 'sm_' + item.id)
                  }
                  .width('100%')
                  .borderRadius(Tokens.rLg)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clip(true)
                }
                .width('100%')
              }, (grp: SimpleGroupSpec) => 'smg_' + grp.title)
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
