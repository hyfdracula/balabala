import { resolveEffectiveDynLayout, resolvePagePad } from '../../common/Adaptive';
import { FloatingBarSpec, FloatingTextPill, FloatingTitlePill, GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Tokens } from '../../common/Tokens';

interface IntOption {
  id: number;
  label: string;
}

const HOME_TABS: SegmentOption[] = [
  { id: 'rcmd', label: '推荐' },
  { id: 'hot', label: '热门' },
  { id: 'bangumi', label: '番剧' },
  { id: 'rank', label: '排行' },
  { id: 'live', label: '直播' }
];

const HOT_SUB_TABS: SegmentOption[] = [
  { id: 'popular', label: '综合热门' },
  { id: 'weekly', label: '每周必看' },
  { id: 'precious', label: '入站必刷' }
];

const BANGUMI_SUB_TABS: IntOption[] = [
  { id: 1, label: '番剧' },
  { id: 4, label: '国创' },
  { id: 3, label: '纪录片' },
  { id: 2, label: '电影' },
  { id: 5, label: '电视剧' }
];

const RANK_PARTITIONS: IntOption[] = [
  { id: 0, label: '全站' },
  { id: 1, label: '动画' },
  { id: 3, label: '音乐' },
  { id: 4, label: '游戏' },
  { id: 36, label: '知识' },
  { id: 188, label: '科技' },
  { id: 234, label: '运动' },
  { id: 223, label: '汽车' },
  { id: 160, label: '生活' },
  { id: 211, label: '美食' },
  { id: 119, label: '鬼畜' },
  { id: 181, label: '影视' }
];

const LIVE_AREAS: IntOption[] = [
  { id: 0, label: '推荐' },
  { id: -1, label: '关注' },
  { id: 2, label: '网游' },
  { id: 3, label: '手游' },
  { id: 6, label: '单机' },
  { id: 1, label: '娱乐' },
  { id: 9, label: '虚拟' },
  { id: 5, label: '电台' }
];

const DYN_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'video', label: '视频' },
  { id: 'article', label: '专栏' }
];

/**
 * 主外壳三页签完全悬浮顶栏（挂载于根 Navigation.title(..., BarStyle.STACK) 作用域内）：
 * - 彻底零顶部遮罩/模糊条/底边线，首页/动态/我的列表内容直接滚动穿透悬浮胶囊与状态栏下方；
 * - 所有悬浮胶囊与圆形操作钮均处于 Navigation 标题栏原生作用域，100% 生效 API 26 硬件 ImmersiveMaterial 液态玻璃折射。
 */
@Component
export struct ShellTopBar {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarGlassMask') topBarGlassMask: boolean = true;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('shellTab') @Watch('onTabSwitch') shellTab: number = 0;

  // 首页状态同步
  @StorageLink('homeActiveTab') homeActiveTab: string = 'rcmd';
  @StorageLink('homeTabDragProgress') homeTabDragProgress: number = -1;
  @StorageLink('homeHotSub') homeHotSub: string = 'popular';
  @StorageLink('homeBangumiType') homeBangumiType: number = 1;
  @StorageLink('homeRankRid') homeRankRid: number = 0;
  @StorageLink('homeLiveAreaId') homeLiveAreaId: number = 0;
  @StorageLink('homeLayout') homeLayout: string = 'grid2';

  // 动态状态同步
  @StorageLink('dynLoggedIn') dynLoggedIn: boolean = false;
  @StorageLink('dynSelectedMid') dynSelectedMid: number = 0;
  @StorageLink('dynSelectedUpName') dynSelectedUpName: string = '';
  @StorageLink('dynFilterType') dynFilterType: string = 'all';
  @StorageLink('dynLayout') dynLayout: string = '';

  // 我的状态同步
  @StorageLink('mineLoggedIn') mineLoggedIn: boolean = false;
  @StorageLink('mineStatusSub') mineStatusSub: string = '点击登录账号';
  @StorageLink('mineUnreadMsg') mineUnreadMsg: number = 0;
  @StorageLink('hideMessageEntry') hideMessageEntry: boolean = false;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('simpleMineShowMessage') simpleMineShowMessage: boolean = true;

  @State private hdrEntered: boolean = true;
  @State private layoutSpinAngle: number = 0;
  @State private layoutIconTick: number = -1;
  @State private dynLayoutSpinAngle: number = 0;
  @State private dynLayoutIconTick: number = -1;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    this.triggerSweep();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private onTabSwitch(): void {
    this.triggerSweep();
  }

  private triggerSweep(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      return;
    }
    this.hdrEntered = false;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
    }
    this.sweepTimer = setTimeout(() => {
      this.sweepTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private colIconRes(): Resource {
    if (this.homeLayout === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (this.homeLayout === 'grid3') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (this.homeLayout === 'large') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.rectangle_split_2x1');
  }

  private dynColIconRes(): Resource {
    const eff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    if (eff === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (eff === 'grid3') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (eff === 'large') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.rectangle_split_2x1');
  }

  private dynTopBtnSize(): number {
    return this.winWidthVp < 360 ? 36 : 40;
  }

  private dynTopIconSize(): number {
    return this.winWidthVp < 360 ? 16 : 18;
  }

  private dynTopGap(): number {
    return this.winWidthVp < 360 ? 5 : (this.winWidthVp < 400 ? 6 : 8);
  }

  private triggerDynLayoutCycle(): void {
    this.dynLayoutIconTick = this.dynLayoutIconTick < 0 ? 1 : (this.dynLayoutIconTick + 1);
    if (Motion.isFlagship(this.motionMode)) {
      this.dynLayoutSpinAngle += 180;
    }
    AppStorage.setOrCreate('dynCycleLayoutTick', Date.now());
  }

  @Builder
  homeTopBar() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        // 左侧悬浮液态玻璃频道分段胶囊（支持跟随横滑实时联动滑块与点击弹性跳转）
        SlidingSegment({
          options: HOME_TABS,
          selected: this.homeActiveTab,
          dragProgress: this.homeTabDragProgress,
          compact: true,
          floatingGlass: true,
          onSelect: (id: string) => {
            this.homeActiveTab = id;
          }
        })

        Blank()
          .hitTestBehavior(HitTestMode.None)

        // 右上角独立悬浮圆形切列按钮（定宽占位，切入番剧页时平滑淡出不引起顶栏高度跳动）
        Stack({ alignContent: Alignment.Center }) {
          if (this.homeActiveTab !== 'bangumi') {
            GlassSymbolButton({
              symbol: this.colIconRes(),
              label: '切换列数',
              btnSize: 40,
              iconSize: 18,
              spinAngle: this.layoutSpinAngle,
              replaceTrigger: this.layoutIconTick,
              onTap: () => {
                this.layoutIconTick = this.layoutIconTick < 0 ? 1 : (this.layoutIconTick + 1);
                if (Motion.isFlagship(this.motionMode)) {
                  this.layoutSpinAngle += 180;
                }
                AppStorage.setOrCreate('homeCycleLayoutTick', Date.now());
              }
            })
              .transition(
                TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std })
                  .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation(Motion.flagshipSnappy()))
              )
          }
        }
        .width(40)
        .height(40)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(VerticalAlign.Center)

      // 二级子分区独立悬浮玻璃条（Stack 同位淡入淡出，切频道时零垂直抖动，全内联响应式渲染）
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.homeActiveTab === 'hot') {
          Row() {
            SlidingSegment({
              options: HOT_SUB_TABS,
              selected: this.homeHotSub,
              compact: true,
              floatingGlass: true,
              onSelect: (id: string) => {
                this.homeHotSub = id;
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
        if (this.homeActiveTab === 'bangumi') {
          Row() {
            Scroll() {
              Row({ space: 2 }) {
                ForEach(BANGUMI_SUB_TABS, (opt: IntOption) => {
                  Text(opt.label)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(this.homeBangumiType === opt.id ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.homeBangumiType === opt.id
                      ? Tokens.accentInk
                      : Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                    .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.homeBangumiType === opt.id
                      ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      : Color.Transparent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      if (this.homeBangumiType !== opt.id) {
                        Haptics.tick();
                        this.homeBangumiType = opt.id;
                      }
                    })
                }, (opt: IntOption) => 'bsub_' + opt.id + '_' + (this.homeBangumiType === opt.id ? '1' : '0'))
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .padding(3)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
            .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
            .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
        if (this.homeActiveTab === 'rank') {
          Row() {
            Scroll() {
              Row({ space: 2 }) {
                ForEach(RANK_PARTITIONS, (opt: IntOption) => {
                  Text(opt.label)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(this.homeRankRid === opt.id ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.homeRankRid === opt.id
                      ? Tokens.accentInk
                      : Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                    .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.homeRankRid === opt.id
                      ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      : Color.Transparent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      if (this.homeRankRid !== opt.id) {
                        Haptics.tick();
                        this.homeRankRid = opt.id;
                      }
                    })
                }, (opt: IntOption) => 'rid_' + opt.id + '_' + (this.homeRankRid === opt.id ? '1' : '0'))
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .constraintSize({ maxWidth: '100%' })
            .padding(3)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
            .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
            .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
        if (this.homeActiveTab === 'live') {
          Row() {
            Scroll() {
              Row({ space: 2 }) {
                ForEach(LIVE_AREAS, (opt: IntOption) => {
                  Text(opt.label)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(this.homeLiveAreaId === opt.id ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.homeLiveAreaId === opt.id
                      ? Tokens.accentInk
                      : Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                    .padding({ left: 11, right: 11, top: 5.5, bottom: 5.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.homeLiveAreaId === opt.id
                      ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      : Color.Transparent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      if (this.homeLiveAreaId !== opt.id) {
                        Haptics.tick();
                        this.homeLiveAreaId = opt.id;
                      }
                    })
                }, (opt: IntOption) => 'larea_' + opt.id + '_' + (this.homeLiveAreaId === opt.id ? '1' : '0'))
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .constraintSize({ maxWidth: '100%' })
            .padding(3)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
            .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
            .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160, curve: Motion.std }))
        }
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  dynamicTopBar() {
    Row({ space: this.dynTopGap() }) {
      // 左侧悬浮标题胶囊（选中特定 UP 主时显示名称并支持一键回到全部关注）
      Row() {
        FloatingTitlePill({
          title: this.dynSelectedMid > 0 && this.dynSelectedUpName !== '' ? this.dynSelectedUpName : '动态',
          subtitle: this.dynSelectedMid > 0 ? '返回全部' : '',
          dotColor: this.dynLoggedIn ? Tokens.accent : Tokens.dim2,
          maxWidthVp: this.dynSelectedMid > 0
            ? Math.max(108, Math.min(210, this.winWidthVp - Tokens.pagePad * 2 - 172))
            : (this.winWidthVp < 360 ? 86 : 120),
          clickable: this.dynSelectedMid > 0,
          onTap: () => {
            if (this.dynSelectedMid > 0) {
              AppStorage.setOrCreate('dynResetUpTick', Date.now());
            }
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

      Blank()
        .hitTestBehavior(HitTestMode.None)

      if (this.dynSelectedMid === 0 && this.dynLoggedIn) {
        Row({ space: this.dynTopGap() }) {
          SlidingSegment({
            options: DYN_FILTER_TABS,
            selected: this.dynFilterType,
            compact: true,
            floatingGlass: true,
            onSelect: (id: string) => {
              this.dynFilterType = id;
            }
          })
          GlassSymbolButton({
            symbol: $r('sys.symbol.plus'),
            label: '发动态',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            onTap: () => {
              AppStorage.setOrCreate('dynComposeTick', Date.now());
            }
          })
          GlassSymbolButton({
            symbol: this.dynColIconRes(),
            label: '切换动态布局',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            spinAngle: this.dynLayoutSpinAngle,
            replaceTrigger: this.dynLayoutIconTick,
            onTap: () => {
              this.triggerDynLayoutCycle();
            }
          })
        }
        .alignItems(VerticalAlign.Center)
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
      } else if (this.dynSelectedMid > 0) {
        Row({ space: this.dynTopGap() }) {
          FloatingTextPill({
            label: '全部动态',
            leadingSymbol: $r('sys.symbol.chevron_left'),
            accentText: true,
            onTap: () => {
              AppStorage.setOrCreate('dynResetUpTick', Date.now());
            }
          })
          GlassSymbolButton({
            symbol: this.dynColIconRes(),
            label: '切换动态布局',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            spinAngle: this.dynLayoutSpinAngle,
            replaceTrigger: this.dynLayoutIconTick,
            onTap: () => {
              this.triggerDynLayoutCycle();
            }
          })
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  mineTopBar() {
    Row({ space: 10 }) {
      // 左侧悬浮标题胶囊（带登录/等级状态圆点）
      Row() {
        FloatingTitlePill({
          title: '我的',
          subtitle: '',
          dotColor: this.mineLoggedIn ? '#10B981' : Tokens.dim2,
          maxWidthVp: 112,
          clickable: true,
          onTap: () => {
            AppStorage.setOrCreate('mineProfileTapTick', Date.now());
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

      Blank()
        .hitTestBehavior(HitTestMode.None)

      if (!this.hideMessageEntry && (!this.simpleSettingsMode || this.simpleMineShowMessage)) {
        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.bell'),
            label: '消息中心',
            btnSize: 40,
            iconSize: 19,
            badgeCount: this.mineUnreadMsg,
            onTap: () => {
              this.stack.pushPathByName('messages', null);
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
      }

      Row() {
        GlassSymbolButton({
          symbol: $r('sys.symbol.gearshape'),
          label: '设置',
          btnSize: 40,
          iconSize: 19,
          onTap: () => {
            this.stack.pushPathByName('settings', null);
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  private hasActiveSubRow(): boolean {
    return this.shellTab === 0 && this.homeActiveTab !== 'rcmd';
  }

  private topMaskHeightVp(): number {
    return this.topInset + (this.hasActiveSubRow() ? (FloatingBarSpec.DOUBLE_H + 6) : (FloatingBarSpec.SINGLE_H + 6));
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarGlassMask) {
        Stack({ alignContent: Alignment.Top }) {
          if (FloatingBarSpec.topMaskBlurEffect(this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality) !== undefined) {
            Row()
              .width('100%')
              .height(this.topInset + (this.hasActiveSubRow() ? 38 : 16))
              .backgroundEffect(FloatingBarSpec.topMaskBlurEffect(this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality))
          }
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              direction: GradientDirection.Bottom,
              colors: FloatingBarSpec.topMaskGradientColors(this.themeDark, this.pureBlackDark)
            })
        }
        .width('100%')
        .height(this.topMaskHeightVp())
        .hitTestBehavior(HitTestMode.None)
      }

      Column() {
        if (this.shellTab === 0) {
          this.homeTopBar()
        } else if (this.shellTab === 1) {
          this.dynamicTopBar()
        } else {
          this.mineTopBar()
        }
      }
      .width('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp),
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
