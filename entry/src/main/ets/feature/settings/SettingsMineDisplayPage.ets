import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import {
  AppSettings,
  DEFAULT_MINE_MODULES,
  DEFAULT_MINE_SHORTCUTS,
  PrefsStore
} from '../../core/storage/PrefsStore';
import {
  mineModuleDesc,
  mineModuleSimpleGateId,
  mineModuleTitle,
  moveMineModule,
  orderedMineModuleIds,
  toggleMineModule
} from '../mine/MineModulesConfig';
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
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsReorderToggleRow,
  SettingsToggleRow,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

/**
 * 我的页显示设置二级页：
 * - 统一管理顶部快捷入口自定义增删与排序、底部模块增删与排序（零裸 Toggle + 稳定 ForEach key）、稍后再看预览、消息中心入口与大会员徽标；
 * - 透明展示与「简洁模式 → 我的页项目」的叠加优先级，并在开启快捷入口/模块或显示消息入口时双向联动同步，杜绝“开了却不显示”。
 */
@Component
export struct SettingsMineDisplayPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_mine_display');
  @Prop anchorId: string = '';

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

  private mineEntryIcon(id: string): Resource {
    if (id === 'history') { return $r('sys.symbol.clock_fill'); }
    if (id === 'offline') { return $r('sys.symbol.arrow_down_circle'); }
    if (id === 'ai_summary') { return $r('sys.symbol.wand_and_stars'); }
    if (id === 'notes') { return $r('sys.symbol.square_and_pencil'); }
    if (id === 'favorites') { return $r('sys.symbol.star_fill'); }
    if (id === 'watch_later') { return $r('sys.symbol.play_square'); }
    if (id === 'bangumi') { return $r('sys.symbol.film'); }
    if (id === 'messages') { return $r('sys.symbol.bell'); }
    if (id === 'following') { return $r('sys.symbol.person_2'); }
    return $r('sys.symbol.square_grid_2x2');
  }

  private mineModuleSubtitle(id: string): string {
    const enabled: boolean = this.cfg.mineModules.indexOf(id) >= 0;
    const gate: string = mineModuleSimpleGateId(id);
    if (this.simpleSettingsMode && enabled && gate !== '' && this.cfg.simpleMineVisibleIds.indexOf(gate) < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    return mineModuleDesc(id);
  }

  private setMineModuleEnabled(modId: string, enable: boolean): void {
    let syncedSimple: boolean = false;
    this.save((c: AppSettings) => {
      c.mineModules = toggleMineModule(c.mineModules, modId, enable);
      if (enable && c.simpleSettingsMode) {
        const gate: string = mineModuleSimpleGateId(modId);
        if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
          c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
          syncedSimple = true;
        }
      }
    });
    if (syncedSimple) {
      Toast.ok('已开启「' + mineModuleTitle(modId) + '」并同步放行简洁模式显示');
    }
  }

  private moveMineModuleBy(modId: string, delta: number): void {
    this.save((c: AppSettings) => {
      c.mineModules = moveMineModule(c.mineModules, modId, delta);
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

            if (this.simpleSettingsMode) {
              SettingsBannerCard({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '简洁模式叠加规则生效中',
                subtitle: '当前已开启简洁模式：「我的」页顶栏消息、资料卡、默认快捷入口与「历史记录 / 稍后再看 / 我的收藏」底部模块需同时在本页与「简洁模式 → 我的页项目」中放行；在本页开启对应项会自动同步放行。',
                actionLabel: '调整简洁项',
                entered: this.entered,
                distanceVp: this.cardDist('b_simple_mine', 0),
                onAction: () => {
                  this.stack.pushPathByName('settings_simple_mode', makeSettingsAnchorParam('', 'mine'));
                }
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('b_simple_mine', n); })
            }

            // 1. 顶部快捷入口自定义增删与排序
            Column({ space: 10 }) {
              Row() {
                SettingsGroupTitle({
                  label: '顶部快捷入口与顺序',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_shortcuts', 40)
                })
                  .layoutWeight(1)
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_shortcuts', n); })
                Text('恢复默认')
                  .id('mine_shortcuts_reset_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomOpacityAnimByDist(this.cardDist('g_shortcuts', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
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
                    icon: this.mineEntryIcon(scId),
                    title: mineShortcutTitle(scId),
                    subtitle: this.mineShortcutSubtitle(scId),
                    isOn: this.cfg.mineShortcuts.indexOf(scId) >= 0,
                    showMoveArrows: this.cfg.mineShortcuts.indexOf(scId) >= 0 && this.cfg.mineShortcuts.length > 1,
                    canMoveUp: this.cfg.mineShortcuts.indexOf(scId) > 0,
                    canMoveDown: this.cfg.mineShortcuts.indexOf(scId) >= 0 &&
                      this.cfg.mineShortcuts.indexOf(scId) < this.cfg.mineShortcuts.length - 1,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_shortcuts', 80),
                    onMoveUp: () => { this.moveMineShortcutBy(scId, -1); },
                    onMoveDown: () => { this.moveMineShortcutBy(scId, 1); },
                    onChanged: (v: boolean) => { this.setMineShortcutEnabled(scId, v); }
                  })
                    .id('mine_shortcut_row_' + scId)
                }, (scId: string) => 'sms_stable_' + scId)
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'mine_shortcuts', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_shortcuts', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_shortcuts')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_shortcuts', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_shortcuts', n); })
            }
            .width('100%')
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_shortcuts', n); })

            // 2. 底部展示模块与排序
            Column({ space: 10 }) {
              Row() {
                SettingsGroupTitle({
                  label: '底部展示模块与顺序',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_modules', 240)
                })
                  .layoutWeight(1)
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_modules', n); })
                Text('恢复默认')
                  .id('mine_modules_reset_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                  .animation(this.useBloom() && this.entered
                    ? Motion.bloomOpacityAnimByDist(this.cardDist('g_modules', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                    : null)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => {
                      c.mineModules = DEFAULT_MINE_MODULES.slice();
                      if (c.simpleSettingsMode) {
                        for (let i = 0; i < DEFAULT_MINE_MODULES.length; i++) {
                          const gate: string = mineModuleSimpleGateId(DEFAULT_MINE_MODULES[i]);
                          if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
                            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
                          }
                        }
                      }
                    });
                    Toast.info('已恢复默认模块');
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column() {
                ForEach(orderedMineModuleIds(this.cfg.mineModules), (modId: string, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  SettingsReorderToggleRow({
                    icon: this.mineEntryIcon(modId),
                    title: mineModuleTitle(modId),
                    subtitle: this.mineModuleSubtitle(modId),
                    isOn: this.cfg.mineModules.indexOf(modId) >= 0,
                    showMoveArrows: this.cfg.mineModules.indexOf(modId) >= 0 && this.cfg.mineModules.length > 1,
                    canMoveUp: this.cfg.mineModules.indexOf(modId) > 0,
                    canMoveDown: this.cfg.mineModules.indexOf(modId) >= 0 &&
                      this.cfg.mineModules.indexOf(modId) < this.cfg.mineModules.length - 1,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_modules', 280),
                    onMoveUp: () => { this.moveMineModuleBy(modId, -1); },
                    onMoveDown: () => { this.moveMineModuleBy(modId, 1); },
                    onChanged: (v: boolean) => { this.setMineModuleEnabled(modId, v); }
                  })
                    .id('mine_module_row_' + modId)
                }, (modId: string) => 'smm_stable_' + modId)
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'mine_modules', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_modules', 280), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_modules')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_modules', 280), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_modules', n); })
            }
            .width('100%')
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_modules', n); })

            // 3. 模块细节与顶栏元素
            SettingsGroupTitle({
              label: '模块细节与顶栏元素',
              entered: this.entered,
              distanceVp: this.cardDist('g_detail', 480)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_detail', n); })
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
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_detail', 520),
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
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_detail', 520),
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
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_detail', 520),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showVipBadge = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'mine_detail', this.winWidthVp))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_detail', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_detail')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_detail', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_detail', n);
              this.recordAnchor('mine_detail', n);
            })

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
      .backgroundColor(Tokens.bg)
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
    .backgroundColor(Tokens.bg)
  }
}
