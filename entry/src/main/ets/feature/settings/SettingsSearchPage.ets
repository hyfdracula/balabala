import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

/**
 * 搜索与发现设置二级页：
 * 收敛原本平铺在一级设置页的搜索主页净化、直达搜索、历史与联想建议开关。
 */
@Component
export struct SettingsSearchPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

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

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '搜索与发现',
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

            SettingsGroupTitle({
              label: '搜索主页净化',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_disp', 0)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_s_disp', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '关闭搜索「搜索发现」',
                subtitle: '开启后搜索主页不再展示「搜索发现」推荐词',
                isOn: this.cfg.hideSearchDiscover,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_disp', 40),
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
                cardDelay: this.cardDelayOf('c_s_disp', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.hideSearchHot = v; });
                  Toast.ok(v ? '已关闭 B 站热搜' : '已开启 B 站热搜');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'search_display'))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_disp', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_disp')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_disp', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_s_disp', n);
              this.recordAnchor('search_display', n);
            })

            SettingsGroupTitle({
              label: '搜索交互与记录',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_behav', 160)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_s_behav', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索按钮直达搜索页',
                subtitle: '点击底部悬浮搜索钮时直接跳转独立搜索页',
                isOn: this.cfg.searchBtnDirect,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_behav', 200),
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
                cardDelay: this.cardDelayOf('c_s_behav', 200),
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
                cardDelay: this.cardDelayOf('c_s_behav', 200),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showSearchSuggest = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'search_behavior'))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_behav', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_behav')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_behav', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_s_behav', n);
              this.recordAnchor('search_behavior', n);
            })

            SettingsGroupTitle({
              label: '相关设置',
              entered: this.entered,
              distanceVp: this.cardDist('g_s_rel', 320)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_s_rel', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.sun_max'),
                title: '搜索结果页沉浸效果',
                subtitle: '功耗相关视觉选项已统一收纳至「高级视觉与光感」',
                valueText: this.cfg.searchResultImmersive ? '已开启' : '已关闭',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_s_rel', 360),
                onTap: () => {
                  this.stack.pushPathByName('settings_advanced_visual', makeSettingsAnchorParam('blur'));
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_s_rel', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_s_rel')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_s_rel', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_s_rel', n); })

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
