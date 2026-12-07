import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_CLASSIC, MOTION_VIVID } from '../../common/Motion';
import { THEME_AUTO, THEME_DARK, THEME_LIGHT, applyAccentColor, applyPureBlackDark } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { ACCENT_PRESETS, AccentPreset, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  AnchorPopupOptions,
  OptionSheetContent,
  PickOption,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow
} from './SettingsWidgets';

const THEME_OPTIONS: PickOption[] = [
  { id: THEME_AUTO, label: '跟随系统', desc: '自动随鸿蒙系统深浅模式切换' },
  { id: THEME_LIGHT, label: '浅色', desc: '明亮干净的日间视觉' },
  { id: THEME_DARK, label: '深色', desc: '深邃低眩光夜间护眼视觉' }
];

const MOTION_OPTIONS: PickOption[] = [
  { id: MOTION_VIVID, label: '灵动', desc: '空间瀑布绽放、180° 图标旋正、顶栏横扫与光效（默认）' },
  { id: MOTION_CLASSIC, label: '经典', desc: '保留统一弹簧、数字翻滚、一镜到底与触感，更简洁克制' }
];

const SKIN_OPTIONS: PickOption[] = [
  { id: 'glass', label: '沉浸光感', desc: '液态玻璃实时模糊与高光描边，通透轻盈' },
  { id: 'solid', label: '经典实色', desc: '零模糊纯实色卡片与清晰边框，极致省电高帧' }
];

const LAYOUT_OPTIONS: PickOption[] = [
  { id: 'list', label: '长条', desc: '单列横向卡片，标题与播放量一目了然' },
  { id: 'grid2', label: '双列卡', desc: '经典双列瀑布流，一屏信息均衡' },
  { id: 'grid3', label: '三列卡', desc: '高密度三列浏览，快速扫图' },
  { id: 'large', label: '大封面', desc: '16:9 宽幅大封面沉浸卡片' }
];

const DYN_LAYOUT_OPTIONS: PickOption[] = [
  { id: '', label: '自动', desc: '平板/大屏默认多列瀑布流，手机默认大卡片' },
  { id: 'list', label: '长条', desc: '紧凑横向条卡片，平板自动扩展为 2~3 列' },
  { id: 'grid2', label: '双列卡', desc: '均衡瀑布流卡片，平板自动扩展为 3~5 列' },
  { id: 'grid3', label: '三列卡', desc: '高密度多列紧凑视图，平板自动扩展为 4~5 列' },
  { id: 'large', label: '大卡片', desc: '经典完整动态卡片（大屏居中限宽阅读）' }
];

const ANIM_OPTIONS: PickOption[] = [
  { id: 'scale', label: '缩放展开', desc: '弹性微缩绽放入场（默认）' },
  { id: 'glow', label: '微亮落位', desc: '轻柔淡入落位，克制细腻' },
  { id: 'float', label: '上浮', desc: '经典纵向轻盈上浮入场' }
];

const MATERIAL_OPTIONS: PickOption[] = [
  { id: 'exquisite', label: '精美', desc: '高饱和原生 HDS 沉浸液态玻璃与光感描边' },
  { id: 'soft', label: '轻柔', desc: '柔和低饱和磨砂质感，柔和通透' },
  { id: 'smooth', label: '流畅', desc: '关闭实时 GPU 模糊，切换至经典实色皮肤' }
];

const TOP_BAR_WIDTH_OPTIONS: PickOption[] = [
  { id: 'fill', label: '铺满', desc: '延伸至右侧按钮，频道标签均匀分布' },
  { id: 'standard', label: '标准', desc: '默认舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊，释放更多顶栏留白（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致轻巧窄幅顶栏，保留更多画面（182vp）' }
];

const DOCK_WIDTH_OPTIONS: PickOption[] = [
  { id: 'auto', label: '自适应', desc: '根据屏幕宽度自动匹配最佳比例' },
  { id: 'standard', label: '标准', desc: '宽裕舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致极简底栏，释放更多画面（182vp）' }
];

const DOCK_LAYOUT_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中', desc: '导航胶囊与右侧功能圆钮整体居中紧邻（默认）' },
  { id: 'split', label: '分开', desc: '导航胶囊靠左、快捷按钮靠右两端分布' }
];

const START_TAB_OPTIONS: PickOption[] = [
  { id: '0', label: '首页（默认）', desc: '启动应用直接进入首页推荐流' },
  { id: '1', label: '动态', desc: '启动应用直接进入关注动态流' },
  { id: '2', label: '我的', desc: '启动应用直接进入个人中心与稍后再看' }
];

const HOME_TAB_OPTIONS: PickOption[] = [
  { id: 'rcmd', label: '推荐（默认）' },
  { id: 'hot', label: '热门' },
  { id: 'bangumi', label: '番剧' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

const UP_TAB_OPTIONS: PickOption[] = [
  { id: 'videos', label: '投稿视频（默认）' },
  { id: 'dynamics', label: '动态' }
];

const HOME_SWIPE_OPTIONS: PickOption[] = [
  { id: 'off', label: '关闭横滑切频道', desc: '彻底杜绝首页滑动误切，仅通过顶部标签点击平滑切换' },
  { id: 'normal', label: '标准灵敏度', desc: '横向滑动即可跟手滑移并平滑切换频道' },
  { id: 'anti', label: '防误触（默认）', desc: '需明显横向手势主导才触发跟手滑移，竖滑刷流防误触' },
  { id: 'strong', label: '强防误触', desc: '需严格水平方向手势才触发跟手滑移，单手刷流零误触' }
];

/**
 * 外观设置二级页：
 * - 主题、8色主题色、交互动效双档（灵动/经典，锚点玻璃下拉实时零重启切换）、
 *   双皮肤（沉浸光感/经典实色）与三档材质、条目展示与入场动效、底栏配置、三级线性马达震动反馈；
 * - 全页采用真实空间距离瀑布绽放（中心轴等比生长，零纵向抖动）与二段 180° 旋正纯色图标。
 */
@Component
export struct SettingsAppearancePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'theme' | 'accent' | 'layout' | 'anim' | 'material' | 'topBarW' | 'dockW' | 'dockL'
  @State private sheetOpen: boolean = false;
  @State private motionPopupOpen: boolean = false;
  @State private skinPopupOpen: boolean = false;
  @State private entered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.wave.reset();
      this.entered = false;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        this.entered = true;
      }, 36);
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    this.activeSheet = kind;
    this.sheetOpen = true;
  }

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
  }

  private accentLabel(): string {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === this.cfg.accentId) {
        return ACCENT_PRESETS[i].name;
      }
    }
    return '珊瑚粉';
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  @Builder
  motionPopupBuilder() {
    AnchorPopupOptions({
      options: MOTION_OPTIONS,
      selectedId: this.cfg.motionMode,
      onPick: (id: string) => {
        this.motionPopupOpen = false;
        const normalized: string = Motion.normalize(id);
        this.save((c: AppSettings) => {
          c.motionMode = normalized;
          c.reduceMotion = normalized === MOTION_CLASSIC;
        });
        Toast.ok(normalized === MOTION_VIVID ? '已切换至「灵动」交互动效' : '已切换至「经典」交互动效');
      }
    })
  }

  @Builder
  skinPopupBuilder() {
    AnchorPopupOptions({
      options: SKIN_OPTIONS,
      selectedId: this.hdsOn ? 'glass' : 'solid',
      onPick: (id: string) => {
        this.skinPopupOpen = false;
        Mat.invalidate();
        const isGlass: boolean = id === 'glass';
        this.save((c: AppSettings) => {
          c.hdsOn = isGlass;
          if (!isGlass) {
            c.materialQuality = 'smooth';
          } else if (c.materialQuality === 'smooth') {
            c.materialQuality = 'exquisite';
          }
        });
        Toast.ok(isGlass ? '已切换至「沉浸光感 · 液态玻璃」皮肤' : '已切换至「经典实色」皮肤');
      }
    })
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'accent') {
      Column({ space: 14 }) {
        Text('主题色')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(ACCENT_PRESETS, (p: AccentPreset) => {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(p.light)
                if (this.cfg.accentId === p.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(18)
                    .fontColor(['#FFFFFF'])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .border({
                width: this.cfg.accentId === p.id ? 2.5 : 0,
                color: p.light
              })
              Text(p.name)
                .fontSize(11.5)
                .fontWeight(this.cfg.accentId === p.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.cfg.accentId === p.id ? Tokens.accent : Tokens.dim)
            }
            .width('24%')
            .margin({ bottom: 12 })
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              applyAccentColor(p.id);
              this.save((c: AppSettings) => { c.accentId = p.id; });
              this.sheetOpen = false;
            })
          }, (p: AccentPreset) => p.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'theme') {
      OptionSheetContent({
        title: '主题模式',
        options: THEME_OPTIONS,
        selectedId: this.cfg.themeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.themeMode = id; });
          AppStorage.setOrCreate('themeReq', id + '|' + Date.now());
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'layout') {
      OptionSheetContent({
        title: '条目展示',
        options: LAYOUT_OPTIONS,
        selectedId: this.cfg.homeLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeLayout = id; });
          this.sheetOpen = false;
          Toast.info('已切换为「' + this.optionLabel(LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'dynLayout') {
      OptionSheetContent({
        title: '动态条目展示',
        options: DYN_LAYOUT_OPTIONS,
        selectedId: this.cfg.dynLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dynLayout = id; });
          this.sheetOpen = false;
          Toast.info('动态布局已切换为「' + this.optionLabel(DYN_LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'anim') {
      OptionSheetContent({
        title: '条目入场动效',
        options: ANIM_OPTIONS,
        selectedId: this.cfg.itemEnterAnim,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.itemEnterAnim = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'material') {
      OptionSheetContent({
        title: '沉浸光感材质',
        options: MATERIAL_OPTIONS,
        selectedId: this.cfg.materialQuality,
        onPick: (id: string) => {
          Mat.invalidate();
          this.save((c: AppSettings) => {
            c.materialQuality = id;
            c.hdsOn = id !== 'smooth';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'topBarW') {
      OptionSheetContent({
        title: '顶部导航栏宽度',
        options: TOP_BAR_WIDTH_OPTIONS,
        selectedId: this.cfg.topBarWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.topBarWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'dockW') {
      OptionSheetContent({
        title: '底部导航栏宽度',
        options: DOCK_WIDTH_OPTIONS,
        selectedId: this.cfg.dockWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'startTab') {
      OptionSheetContent({
        title: '默认启动页',
        options: START_TAB_OPTIONS,
        selectedId: String(this.cfg.defaultStartTab),
        onPick: (id: string) => {
          const idx: number = Number(id);
          this.save((c: AppSettings) => { c.defaultStartTab = Number.isFinite(idx) ? idx : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeTab') {
      OptionSheetContent({
        title: '首页默认频道',
        options: HOME_TAB_OPTIONS,
        selectedId: this.cfg.defaultHomeTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.defaultHomeTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'upTab') {
      OptionSheetContent({
        title: 'UP 主空间默认标签',
        options: UP_TAB_OPTIONS,
        selectedId: this.cfg.upSpaceDefaultTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.upSpaceDefaultTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeSwipe') {
      OptionSheetContent({
        title: '首页横滑切频道防误触阈值',
        options: HOME_SWIPE_OPTIONS,
        selectedId: this.cfg.homeSwipeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeSwipeMode = id; });
          this.sheetOpen = false;
        }
      })
    } else {
      OptionSheetContent({
        title: '页签与迷你栏布局',
        options: DOCK_LAYOUT_OPTIONS,
        selectedId: this.cfg.dockLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockLayout = id; });
          this.sheetOpen = false;
        }
      })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '外观设置',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll() {
          Column({ space: 9 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({
                label: '主题',
                entered: this.entered,
                distanceVp: this.cardDist('g_theme', 0)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_theme', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.moon'),
                  title: '主题',
                  valueText: this.optionLabel(THEME_OPTIONS, this.cfg.themeMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('theme'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.paintpalette'),
                  title: '主题色',
                  valueText: this.accentLabel(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('accent'); }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.moon_fill'),
                    title: '纯黑深色主题（AMOLED）',
                    subtitle: '深色模式下采用 #000000 纯黑背景，护眼且更省电',
                    isOn: this.cfg.pureBlackDark,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_theme', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.pureBlackDark = v; });
                      applyPureBlackDark(v);
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.eye_slash'),
                    title: '深色下封面压暗护眼',
                    subtitle: '深色模式下为明亮视频封面叠加柔和压暗滤镜（查看大图不受影响）',
                    isOn: this.cfg.darkCoverDim,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_theme', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.darkCoverDim = v; });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_theme', n); })

              if (!this.simpleSettingsMode) {
                SettingsGroupTitle({
                  label: '动效与皮肤',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_motion', 140)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_motion', n); })

                // 独立圆角卡：交互动效（灵动/经典 锚点玻璃下拉实时零重启切换）
                Column() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.wand_and_stars'),
                    title: '交互动效',
                    subtitle: '灵动（瀑布绽放/180°旋正/顶栏横扫） / 经典',
                    valueText: this.optionLabel(MOTION_OPTIONS, this.cfg.motionMode),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_motion', 180),
                    onTap: () => { this.motionPopupOpen = true; }
                  })
                    .bindPopup(
                      this.motionPopupOpen,
                      Mat.popupOpts(
                        this.hdsOn,
                        () => { this.motionPopupBuilder(); },
                        Placement.BottomRight,
                        { x: -12, y: 2 },
                        (visible: boolean) => { this.motionPopupOpen = visible; },
                        18,
                        Motion.popupMenuTransition(this.motionMode, true)
                      )
                    )
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                    title: '一镜到底转场',
                    subtitle: '视频卡片进播放页、搜索页弹出展开与查看大图平滑归位（关闭则保留默认转场）',
                    isOn: this.cfg.longTakeTransitionOn,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_motion', 180),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.longTakeTransitionOn = v; });
                      Toast.ok(v ? '已开启一镜到底转场' : '已关闭一镜到底，恢复默认转场');
                    }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.rectangle_stack'),
                    title: '视觉皮肤',
                    subtitle: '沉浸光感（液态玻璃） / 经典实色',
                    valueText: this.hdsOn ? '沉浸光感' : '经典实色',
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_motion', 180),
                    onTap: () => { this.skinPopupOpen = true; }
                  })
                    .bindPopup(
                      this.skinPopupOpen,
                      Mat.popupOpts(
                        this.hdsOn,
                        () => { this.skinPopupBuilder(); },
                        Placement.BottomRight,
                        { x: -12, y: 2 },
                        (visible: boolean) => { this.skinPopupOpen = visible; },
                        18,
                        Motion.popupMenuTransition(this.motionMode, true)
                      )
                    )
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.paintbrush'),
                    title: '沉浸光感材质',
                    subtitle: '精美 / 轻柔 / 流畅',
                    valueText: this.optionLabel(MATERIAL_OPTIONS, this.cfg.materialQuality),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_motion', 180),
                    onTap: () => { this.openSheet('material'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.rectangle_stack'),
                    title: '顶部栏渐变玻璃遮罩',
                    subtitle: '可选在顶部导航背后叠加渐变玻璃衬底（默认关闭，不遮挡控件与内容）',
                    isOn: this.cfg.topBarGlassMask,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_motion', 180),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.topBarGlassMask = v;
                        c.topBarGlassMaskMigratedV2 = true;
                      });
                      Toast.ok(v ? '已开启顶部栏渐变玻璃遮罩' : '已关闭顶部栏渐变玻璃遮罩');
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
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_motion', n); })
              }

              SettingsGroupTitle({
                label: '首页与卡片',
                entered: this.entered,
                distanceVp: this.cardDist('g_ui', 340)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_ui', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '条目展示',
                  subtitle: '长条 / 双列卡 / 三列卡 / 大封面',
                  valueText: this.optionLabel(LAYOUT_OPTIONS, this.cfg.homeLayout),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('layout'); }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.square_grid_2x2'),
                    title: '动态条目展示',
                    subtitle: '自动 / 长条 / 双列卡 / 三列卡 / 大卡片',
                    valueText: this.optionLabel(DYN_LAYOUT_OPTIONS, this.cfg.dynLayout),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ui', 380),
                    onTap: () => { this.openSheet('dynLayout'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.bolt_fill'),
                    title: '条目入场动效',
                    subtitle: '缩放展开 / 微亮落位 / 上浮',
                    valueText: this.optionLabel(ANIM_OPTIONS, this.cfg.itemEnterAnim),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ui', 380),
                    onTap: () => { this.openSheet('anim'); }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_ui', n); })

              if (!this.simpleSettingsMode) {
                SettingsGroupTitle({
                  label: '顶栏与底栏',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_dock', 500)
                })
                  .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_dock', n); })

                Column() {
                  SettingsLinkRow({
                    title: '顶部导航栏宽度',
                    subtitle: '铺满 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(TOP_BAR_WIDTH_OPTIONS, this.cfg.topBarWidth),
                    showArrow: false,
                    onTap: () => { this.openSheet('topBarW'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '底部导航栏宽度',
                    subtitle: '自适应 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(DOCK_WIDTH_OPTIONS, this.cfg.dockWidth),
                    showArrow: false,
                    onTap: () => { this.openSheet('dockW'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '页签与迷你栏布局',
                    subtitle: '居中 / 分开（默认居中）',
                    valueText: this.optionLabel(DOCK_LAYOUT_OPTIONS, this.cfg.dockLayout),
                    showArrow: false,
                    onTap: () => { this.openSheet('dockL'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '顶栏滚动隐藏',
                    subtitle: '首页与动态上滑隐藏顶部悬浮栏，下滑恢复',
                    isOn: this.cfg.topBarAutoHide,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.topBarAutoHide = v; });
                      if (!v) {
                        AppStorage.setOrCreate('topBarHidden', false);
                      }
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '底栏滚动隐藏',
                    subtitle: '上滑隐藏悬浮页签栏，下滑恢复',
                    isOn: this.cfg.dockAutoHide,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dockAutoHide = v; });
                      if (!v) {
                        AppStorage.setOrCreate('dockHidden', false);
                      }
                    }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '默认启动页',
                    subtitle: '冷启动应用时默认进入的底栏页签',
                    valueText: this.optionLabel(START_TAB_OPTIONS, String(this.cfg.defaultStartTab)),
                    showArrow: false,
                    onTap: () => { this.openSheet('startTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '首页默认频道',
                    subtitle: '进入首页时默认打开的内容频道',
                    valueText: this.optionLabel(HOME_TAB_OPTIONS, this.cfg.defaultHomeTab),
                    showArrow: false,
                    onTap: () => { this.openSheet('homeTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '首页横滑切频道',
                    subtitle: '调整灵敏度或关闭横滑切换',
                    valueText: this.optionLabel(HOME_SWIPE_OPTIONS, this.cfg.homeSwipeMode),
                    showArrow: false,
                    onTap: () => { this.openSheet('homeSwipe'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    title: 'UP 主空间默认标签',
                    subtitle: '打开 UP 主个人空间时优先展示投稿视频或动态',
                    valueText: this.optionLabel(UP_TAB_OPTIONS, this.cfg.upSpaceDefaultTab),
                    showArrow: false,
                    onTap: () => { this.openSheet('upTab'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '返回时直接退出',
                    subtitle: '关闭后在「动态 / 我的」按返回先切回「首页」，再按退出应用',
                    isOn: this.cfg.backExitDirect,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.backExitDirect = v; });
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
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_dock', n); })
              }

              SettingsGroupTitle({
                label: '触感反馈',
                entered: this.entered,
                distanceVp: this.cardDist('g_hap', 700)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_hap', n); })

              Column() {
                SettingsToggleRow({
                  title: '震动反馈',
                  subtitle: '全站语义线性马达触感与页签轻触反馈',
                  isOn: this.cfg.haptics,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.haptics = v; });
                  }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '点赞震动反馈',
                    subtitle: '点赞成功时的触感确认，取消点赞不震',
                    isOn: this.cfg.likeHaptics,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.likeHaptics = v; });
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '三连长按震动',
                    subtitle: '长按点赞三连期间持续震动，松手即停',
                    isOn: this.cfg.tripleHoldHaptics,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.tripleHoldHaptics = v; });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_hap', n); })

              if (this.simpleSettingsMode) {
                Text('当前处于简洁模式，已隐藏进阶外观与顶栏/底栏自定义项；可在设置底部关闭「简洁模式」查看全部。')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: 6, right: 6, top: 2 })
              }

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点挂载 bindSheet，杜绝同节点冲突
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.sheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 应用图标切换页：基于 HarmonyOS API 26 bundleManager.setAlternateIcon，
 * 全部采用规范分层图标（不透明背景层 + 透明前景层），支持 3 款可明显区分的桌面图标即时切换并校验生效状态。
 */
@Component
export struct SettingsAppIconPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private selectedIcon: string = PrefsStore.settings().appIcon;
  @State private switching: boolean = false;
  @State private statusNote: string = '点击下方图标即可即时切换桌面图标（分身应用与第三方自定义主题不支持）';

  aboutToAppear(): void {
    this.syncSystemIconState();
  }

  private syncSystemIconState(): void {
    try {
      bundleManager.getAlternateIcons().then((list: Array<bundleManager.AlternateIconInfo>) => {
        let active: string = '';
        for (let i = 0; i < list.length; i++) {
          if (list[i].enabled) {
            active = list[i].iconName;
            break;
          }
        }
        this.selectedIcon = active;
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.appIcon !== active) {
          cfg.appIcon = active;
          PrefsStore.saveSettings(cfg);
        }
        this.statusNote = '系统已就绪 · 当前启用：' + this.iconTitleOf(active) + '（已注册 ' + list.length + ' 个备用图标）';
      }).catch((err: BusinessError) => {
        if (err.code === 17700311) {
          this.statusNote = '检测到应用分身环境，系统暂不支持切换分身图标';
        } else {
          this.statusNote = '系统查询图标状态返回（' + err.code + '）：' + err.message;
        }
      });
    } catch (_e) {
      this.statusNote = '当前系统版本暂不支持 API 26 本地备用图标切换';
    }
  }

  private iconTitleOf(name: string): string {
    if (name === 'dark_bala') {
      return '暗黑 Bala';
    }
    if (name === 'tv_pink') {
      return '萌粉电视';
    }
    return '经典默认';
  }

  private async pickIcon(name: string): Promise<void> {
    if (this.switching) {
      return;
    }
    this.switching = true;
    Haptics.confirm();
    try {
      await bundleManager.setAlternateIcon(name);
      // 立即反查系统 BMS 确认真实生效状态，避免假成功
      let verified: string = name;
      try {
        const list: Array<bundleManager.AlternateIconInfo> = await bundleManager.getAlternateIcons();
        verified = '';
        for (let i = 0; i < list.length; i++) {
          if (list[i].enabled) {
            verified = list[i].iconName;
            break;
          }
        }
      } catch (_ve) {
      }
      this.selectedIcon = verified;
      const cfg: AppSettings = PrefsStore.settings();
      cfg.appIcon = verified;
      PrefsStore.saveSettings(cfg);
      this.statusNote = '切换已生效 · 当前桌面图标：' + this.iconTitleOf(verified) + '（返回桌面即可看到新图标）';
      Haptics.success();
      Toast.ok('已切换为「' + this.iconTitleOf(verified) + '」桌面图标');
    } catch (e) {
      const err = e as BusinessError;
      if (err.code === 17700309 && name === '') {
        this.selectedIcon = '';
        const cfg: AppSettings = PrefsStore.settings();
        cfg.appIcon = '';
        PrefsStore.saveSettings(cfg);
        this.statusNote = '当前已为「经典默认」桌面图标';
        Toast.ok('当前已为默认桌面图标');
      } else if (err.code === 17700310) {
        this.statusNote = '切换被系统拒绝（17700310）：请检查是否开启了自定义桌面主题或应用分身，切换回系统默认主题后重试';
        Toast.err('自定义主题或分身下暂不支持更换图标（17700310）');
      } else if (err.code === 17700308) {
        this.statusNote = '图标名称未在安装包中注册（17700308），请重新覆盖安装最新版本';
        Toast.err('图标资源未注册（17700308）');
      } else {
        const codeStr: string = err.code !== undefined ? String(err.code) : '不支持';
        this.statusNote = '切换失败（' + codeStr + '）：' + (err.message !== undefined ? err.message : '系统未支持该接口');
        Toast.err('图标切换失败（' + codeStr + '）');
      }
    }
    this.switching = false;
  }

  @Builder
  iconOptionCard(name: string, label: string, sub: string, res: Resource) {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(res)
          .width(72)
          .height(72)
          .borderRadius(17)
          .objectFit(ImageFit.Cover)
          .border({
            width: this.selectedIcon === name ? 2.5 : 0.5,
            color: this.selectedIcon === name ? Tokens.accent : Tokens.line
          })
        if (this.selectedIcon === name) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(12)
              .fontColor(['#FFFFFF'])
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor(Tokens.accent)
          .border({ width: 1.5, color: Tokens.bg })
        }
      }
      .width(76)
      .height(76)

      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontWeight(this.selectedIcon === name ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.selectedIcon === name ? Tokens.accent : Tokens.fg)

      Text(sub)
        .fontSize(11)
        .fontColor(Tokens.dim2)
    }
    .layoutWeight(1)
    .padding({ top: 18, bottom: 16 })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      void this.pickIcon(name);
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '应用图标',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 14 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          Row() {
            this.iconOptionCard('', '经典默认', '粉色播放电视', $r('app.media.icon_default_tv'))
            this.iconOptionCard('dark_bala', '暗黑 Bala', '曜石黑双色标', $r('app.media.icon_default_dark'))
            this.iconOptionCard('tv_pink', '萌粉电视', 'Bala 粉框', $r('app.media.icon_tv_pink'))
          }
          .width('100%')
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border(Mat.cardBorder(this.hdsOn))

          Column({ space: 6 }) {
            Text(this.statusNote)
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .lineHeight(18)
              .width('100%')
            Text('提示：若手机在「主题」中应用了包含本应用图标的第三方自定义主题，鸿蒙系统会拦截动态换标（错误码 17700310），切回系统官方主题后即可立即生效。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border(Mat.cardBorder(this.hdsOn))

          Blank().height(this.bottomInset + 24)
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
