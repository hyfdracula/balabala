import { SafeArea } from '../../common/SafeArea';
import { Tokens } from '../../common/Tokens';
import { playerClampSliderValueMs } from '../player/PlayerSliderClockRules';
import {
  StoryPureProgressBarLayout,
  storyComputePureProgressBarLayout
} from './StoryPureModeRules';
import { StorySponsorModel, StorySponsorTrackOverlay } from './StorySponsorView';

/**
 * Story 竖屏连刷「纯净沉浸模式」底部极简可拖动进度条（独立抽离自 StoryPage.ets，避免主文件膨胀）：
 * - 参考 B 站原生竖屏模式：隐藏作者、标题、互动栏、发弹幕与重渐变幕布，仅在屏幕底边保留极简轻透进度条；
 * - 支持直接触摸拖动快进/快退（拖动时自动由宿主 StoryCenterGestureHudOverlay 展示居中精确时间，轨道与滑块适度放大）；
 * - 固定暗底光学作用域 `WithTheme(DARK)`，自动避让屏幕底部物理圆角，空降助手彩色片段同步叠加渲染；
 * - 仅占据底部 22~24vp 紧凑触控条，外层 `HitTestMode.Transparent`、滑轨 `HitTestMode.BLOCK_HIERARCHY`，绝不截断舞台单击/滑动手势。
 */
@Component
export struct StoryPureProgressBar {
  @Prop currentMs: number = 0;
  @Prop durationMs: number = 0;
  @Prop isSeeking: boolean = false;
  @ObjectLink sponsorModel: StorySponsorModel;
  @Prop stageW: number = 390;
  @Prop stageH: number = 844;
  @Prop bottomInset: number = 20;
  @Prop screenCornerBL: number = 0;
  @Prop screenCornerBR: number = 0;
  @Prop portraitFsProgressPos: string = 'bottom';
  @Prop compactViewport: boolean = false;
  @Prop ultraShortViewport: boolean = false;
  @Prop overlayOpacity: number = 1.0;

  onTouchActive: (active: boolean) => void = () => {};
  onSliderChange: (val: number, mode: SliderChangeMode) => void = () => {};
  onSliderTouch: (ev: TouchEvent) => void = () => {};

  aboutToDisappear(): void {
    this.onTouchActive(false);
  }

  private layout(): StoryPureProgressBarLayout {
    return storyComputePureProgressBarLayout({
      stageW: this.stageW,
      stageH: this.stageH,
      bottomInset: this.bottomInset,
      screenCornerBL: this.screenCornerBL,
      screenCornerBR: this.screenCornerBR,
      isMultiWindow: SafeArea.isCurrentMultiWindow(),
      portraitFsProgressPos: this.portraitFsProgressPos,
      compactViewport: this.compactViewport,
      ultraShortViewport: this.ultraShortViewport
    });
  }

  private trackThicknessNow(spec: StoryPureProgressBarLayout): number {
    return this.isSeeking ? spec.draggingTrackThicknessVp : spec.idleTrackThicknessVp;
  }

  private thumbSizeNow(spec: StoryPureProgressBarLayout): number {
    return this.isSeeking ? spec.draggingThumbSizeVp : spec.idleThumbSizeVp;
  }

  private progressRatioNow(): number {
    if (!Number.isFinite(this.durationMs) || this.durationMs <= 0) {
      return 0;
    }
    const clamped: number = playerClampSliderValueMs(this.currentMs, this.durationMs);
    return Math.max(0, Math.min(1, clamped / this.durationMs));
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Slider({
            value: playerClampSliderValueMs(this.currentMs, this.durationMs),
            min: 0,
            max: Math.max(1000, this.durationMs),
            style: SliderStyle.OutSet
          })
            .id('story_pure_progress_slider')
            .accessibilityText('纯净模式播放进度条')
            .width('100%')
            .height(this.layout().barHeightVp)
            .trackThickness(this.trackThicknessNow(this.layout()))
            .blockSize({
              width: this.thumbSizeNow(this.layout()),
              height: this.thumbSizeNow(this.layout())
            })
            .trackColor('#40FFFFFF')
            .selectedColor(Tokens.accent)
            .blockColor(this.isSeeking ? '#FFFFFF' : '#E6FFFFFF')
            .onChange((val: number, mode: SliderChangeMode) => {
              this.onSliderChange(val, mode);
            })
            .onTouch((ev: TouchEvent) => {
              this.onSliderTouch(ev);
              if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
                this.onTouchActive(true);
              } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                this.onTouchActive(false);
              }
            })

          StorySponsorTrackOverlay({
            sponsorModel: this.sponsorModel,
            durationMs: this.durationMs,
            progressRatio: this.progressRatioNow(),
            trackThickness: this.trackThicknessNow(this.layout()),
            thumbRadius: this.thumbSizeNow(this.layout()) / 2
          })
        }
        .width('100%')
        .height(this.layout().barHeightVp)
        .clip(false)
        .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
      }
      .id('story_pure_progress_bar')
      .width('100%')
      .padding({
        left: this.layout().leftPadVp,
        right: this.layout().rightPadVp,
        bottom: this.layout().bottomPadVp
      })
      .opacity(this.overlayOpacity)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
