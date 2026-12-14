import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ALL_MINE_MODULES,
  AppSettings,
  DEFAULT_MINE_MODULES,
  DEFAULT_MINE_SHORTCUTS,
  PrefsStore
} from '../../core/storage/PrefsStore';
import {
  mineShortcutDesc,
  mineShortcutSimpleGateId,
  mineShortcutTitle,
  moveMineShortcut,
  orderedMineShortcutIds,
  toggleMineShortcut
} from '../mine/MineShortcutsConfig';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  SettingsBannerCard,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsReorderToggleRow,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

/**
 * 我的页显示设置二级页：
 * - 统一管理顶部快捷入口自定义增删与排序、底部模块增删与排序（零裸 Toggle + 稳定 ForEach key）、稍后再看预览、消息中心入口与大会员徽标；
 * - 透明展示与「简洁模式 → 我的页项目」的叠加优先级，并在开启快捷入口/模块或显示消息入口时双向联动同步，杜绝“开了却不显示”。
 */
@Component
export struct SettingsMineDisplayPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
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

  private mineShortcutSubtitle(id: string): string {
    const enabled: boolean = this.cfg.mineShortcuts.indexOf(id) >= 0;
    const gate: string = mineShortcutSimpleGateId(id);
    if (this.simpleSettingsMode && enabled && gate !== '' && this.cfg.simpleMineVisibleIds.indexOf(gate) < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    return mineShortcutDesc(id);
  }

  private setMineShortcutEnabled(scId: string, enable: boolean): void {
    let syncedSimple: boolean = false;
    this.save((c: AppSettings) => {
      c.mineShortcuts = toggleMineShortcut(c.mineShortcuts, scId, enable);
      if (enable && c.simpleSettingsMode) {
        const gate: string = mineShortcutSimpleGateId(scId);
        if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
          c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
          syncedSimple = true;
        }
      }
    });
    if (syncedSimple) {
      Toast.ok('已开启「' + mineShortcutTitle(scId) + '」并同步放行简洁模式显示');
    }
  }

  private moveMineShortcutBy(scId: string, delta: number): void {
    this.save((c: AppSettings) => {
      c.mineShortcuts = moveMineShortcut(c.mineShortcuts, scId, delta);
    });
  }

  private mineModuleName(id: string): string {
    if (id === 'watch_later') { return '稍后再看'; }
    if (id === 'favorites') { return '我的收藏'; }
    if (id === 'history') { return '历史记录'; }
    if (id === 'bangumi') { return '追番 · 影视'; }
    if (id === 'offline') { return '离线缓存'; }
    if (id === 'ai_summary') { return 'AI 总结'; }
    if (id === 'notes') { return '视频笔记'; }
    return id;
  }

  private mineModuleSubtitle(id: string): string {
    if (!this.simpleSettingsMode) {
      return '';
    }
    const enabled: boolean = this.cfg.mineModules.indexOf(id) >= 0;
    if (!enabled) {
      return '';
    }
    if (id === 'watch_later' && this.cfg.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    if (id === 'favorites' && this.cfg.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    return '';
  }

  private orderedMineModuleIds(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.cfg.mineModules.length; i++) {
      const id: string = this.cfg.mineModules[i];
      if (ALL_MINE_MODULES.indexOf(id) >= 0 && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    for (let i = 0; i < ALL_MINE_MODULES.length; i++) {
      const id: string = ALL_MINE_MODULES[i];
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    return out;
  }

  private setMineModuleEnabled(modId: string, enable: boolean): void {
    let syncedSimple: boolean = false;
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.filter((x: string) => x !== modId);
      if (enable) {
        next.push(modId);
        if (c.simpleSettingsMode) {
          if (modId === 'watch_later' && c.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_watch_later']);
            syncedSimple = true;
          } else if (modId === 'favorites' && c.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_favorites']);
            syncedSimple = true;
          }
        }
      }
      c.mineModules = next;
    });
    if (syncedSimple) {
      Toast.ok('已开启「' + this.mineModuleName(modId) + '」并同步放行简洁模式显示');
    }
  }

  private moveMineModule(modId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.slice();
      const idx: number = next.indexOf(modId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.mineModules = next;
      }
    });
  }

  private isWatchLaterEnabled(): boolean {
    return this.cfg.mineModules.indexOf('watch_later') >= 0;
  }

  private isMessageHiddenBySimple(): boolean {
    return this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_message') < 0;
  }

  private isProfileHiddenBySimple(): boolean {
    return this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_profile') < 0;
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '我的页显示设置',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            if (this.simpleSettingsMode) {
              SettingsBannerCard({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '简洁模式叠加规则生效中',
                subtitle: '当前已开启简洁模式：「我的」页顶栏消息、资料卡、默认快捷入口与「稍后再看 / 我的收藏」底部模块需同时在本页与「简洁模式 → 我的页项目」中放行；在本页开启对应项会自动同步放行。',
                actionLabel: '调整简洁项',
                onAction: () => {
                  this.stack.pushPathByName('settings_simple_mode', makeSettingsAnchorParam('', 'mine'));
                }
              })
            }

            // 1. 顶部快捷入口自定义增删与排序
            Column({ space: 10 }) {
              Row() {
                SettingsGroupTitle({ label: '顶部快捷入口与顺序' })
                  .layoutWeight(1)
                Text('恢复默认')
                  .id('mine_shortcuts_reset_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => {
                      c.mineShortcuts = DEFAULT_MINE_SHORTCUTS.slice();
                      if (c.simpleSettingsMode) {
                        for (let i = 0; i < DEFAULT_MINE_SHORTCUTS.length; i++) {
                          const gate: string = mineShortcutSimpleGateId(DEFAULT_MINE_SHORTCUTS[i]);
                          if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
                            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
                          }
                        }
                      }
                    });
                    Toast.info('已恢复默认快捷入口');
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column() {
                ForEach(orderedMineShortcutIds(this.cfg.mineShortcuts), (scId: string, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  SettingsReorderToggleRow({
                    title: mineShortcutTitle(scId),
                    subtitle: this.mineShortcutSubtitle(scId),
                    isOn: this.cfg.mineShortcuts.indexOf(scId) >= 0,
                    showMoveArrows: this.cfg.mineShortcuts.indexOf(scId) >= 0 && this.cfg.mineShortcuts.length > 1,
                    canMoveUp: this.cfg.mineShortcuts.indexOf(scId) > 0,
                    canMoveDown: this.cfg.mineShortcuts.indexOf(scId) >= 0 &&
                      this.cfg.mineShortcuts.indexOf(scId) < this.cfg.mineShortcuts.length - 1,
                    onMoveUp: () => { this.moveMineShortcutBy(scId, -1); },
                    onMoveDown: () => { this.moveMineShortcutBy(scId, 1); },
                    onChanged: (v: boolean) => { this.setMineShortcutEnabled(scId, v); }
                  })
                    .id('mine_shortcut_row_' + scId)
                }, (scId: string) => 'sms_stable_' + scId)
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'mine_shortcuts'))
              .clip(true)
            }
            .width('100%')
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_shortcuts', n); })

            // 2. 底部展示模块与排序
            Column({ space: 10 }) {
              Row() {
                SettingsGroupTitle({ label: '底部展示模块与顺序' })
                  .layoutWeight(1)
                Text('恢复默认')
                  .id('mine_modules_reset_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => {
                      c.mineModules = DEFAULT_MINE_MODULES.slice();
                      if (c.simpleSettingsMode) {
                        if (c.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
                          c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_watch_later']);
                        }
                        if (c.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
                          c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_favorites']);
                        }
                      }
                    });
                    Toast.info('已恢复默认模块');
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column() {
                ForEach(this.orderedMineModuleIds(), (modId: string, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  SettingsReorderToggleRow({
                    title: this.mineModuleName(modId),
                    subtitle: this.mineModuleSubtitle(modId),
                    isOn: this.cfg.mineModules.indexOf(modId) >= 0,
                    showMoveArrows: this.cfg.mineModules.indexOf(modId) >= 0 && this.cfg.mineModules.length > 1,
                    canMoveUp: this.cfg.mineModules.indexOf(modId) > 0,
                    canMoveDown: this.cfg.mineModules.indexOf(modId) >= 0 &&
                      this.cfg.mineModules.indexOf(modId) < this.cfg.mineModules.length - 1,
                    onMoveUp: () => { this.moveMineModule(modId, -1); },
                    onMoveDown: () => { this.moveMineModule(modId, 1); },
                    onChanged: (v: boolean) => { this.setMineModuleEnabled(modId, v); }
                  })
                }, (modId: string) => 'smm_stable_' + modId)
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'mine_modules'))
              .clip(true)
            }
            .width('100%')
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_modules', n); })

            // 2. 模块细节与顶栏元素
            SettingsGroupTitle({ label: '模块细节与顶栏元素' })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.clock'),
                title: '我的页显示稍后再看预览',
                subtitle: !this.isWatchLaterEnabled()
                  ? '需先在上方开启「稍后再看」模块'
                  : (this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_watch_later') < 0
                    ? '当前被简洁模式隐藏，放行「稍后再看」后生效'
                    : '在稍后再看模块内横向展示最近待看视频封面'),
                isOn: this.cfg.mineShowWatchLaterPreview,
                disabled: !this.isWatchLaterEnabled(),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.mineShowWatchLaterPreview = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '隐藏消息中心入口',
                subtitle: !this.cfg.hideMessageEntry && this.isMessageHiddenBySimple()
                  ? '当前未隐藏，但被「简洁模式 → 我的页项目」隐藏；可点上方按钮放行'
                  : '隐藏「我的」页顶部的通知消息中心按钮，减少社交干扰',
                isOn: this.cfg.hideMessageEntry,
                onChanged: (v: boolean) => {
                  let syncedSimpleMsg: boolean = false;
                  this.save((c: AppSettings) => {
                    c.hideMessageEntry = v;
                    if (!v && c.simpleSettingsMode && c.simpleMineVisibleIds.indexOf('mine_message') < 0) {
                      c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_message']);
                      syncedSimpleMsg = true;
                    }
                  });
                  if (syncedSimpleMsg) {
                    Toast.ok('已恢复消息中心入口（已同步放行简洁模式）');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.crown'),
                title: '显示年度大会员徽标',
                subtitle: this.isProfileHiddenBySimple()
                  ? '当前个人资料卡已被简洁模式隐藏，放行资料卡后生效'
                  : '在「我的」页个人资料卡片中展示大会员身份徽标',
                isOn: this.cfg.showVipBadge,
                disabled: this.isProfileHiddenBySimple(),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showVipBadge = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'mine_detail'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_detail', n); })

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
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
