import { CommonModifier } from '@kit.ArkUI';
import { isCompactWidth, resolvePagePad } from '../../common/Adaptive';
import { DOCK_BOTTOM_OFFSET_DEFAULT, resolveDockBottomMarginVp } from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PrefsStore } from '../../core/storage/PrefsStore';

const MINI_AUTO_COLLAPSE_MS: number = 6500;

/**
 * 全局悬浮迷你音频播放控件（挂载于 Index 根页面顶层，脱离视频播放页独立常驻）：
 * - 默认模式（audioMiniRightMode = false）：悬停于底栏胶囊正上方的全宽迷你播放条（底栏隐藏时平滑下沉贴底）；
 * - 右侧迷你模式（audioMiniRightMode = true）：收起为屏幕右侧边缘圆形迷你悬浮球，带环形播放进度与状态角标，
 *   支持上下拖动调位并记忆、点击向左展开紧凑播控胶囊（播放/暂停 · 下一首 · 关闭 · 收起，点封面/曲名进全屏音乐台），
 *   点空白区域、点收起键、右滑或空闲后自动收起，避免与底部导航栏形成双导航栏；
 * - 进入视频播放页、Story 竖屏连刷、全屏或大图预览时自动隐退，完整兼容沉浸光感液态玻璃与经典实色双皮肤、深浅色与 AMOLED 纯黑。
 */
@Component
export struct AudioMiniBar {
  @StorageLink('audioActive') @Watch('onMiniContextChanged') audioActive: boolean = false;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('audioBuffering') audioBuffering: boolean = false;
  @StorageLink('audioError') audioError: string = '';
  @StorageLink('audioTitle') audioTitle: string = '';
  @StorageLink('audioArtist') audioArtist: string = '';
  @StorageLink('audioCover') audioCover: string = '';
  @StorageLink('audioIsLive') audioIsLive: boolean = false;
  @StorageLink('audioPosMs') audioPosMs: number = 0;
  @StorageLink('audioDurMs') audioDurMs: number = 0;
  @StorageLink('audioQualityLabel') audioQualityLabel: string = '音频';
  @StorageLink('audioPlayerSheetOpen') @Watch('onMiniContextChanged') audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) @Watch('onMiniContextChanged') audioMiniRightMode: boolean =
    PrefsStore.settings().audioMiniRightMode;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_Y_RATIO) audioMiniRightYRatio: number =
    PrefsStore.settings().audioMiniRightYRatio;

  @StorageLink('navStackDepth') @Watch('onMiniContextChanged') navStackDepth: number = 0;
  @StorageLink('navTopRoute') @Watch('onMiniContextChanged') navTopRoute: string = '';
  @StorageLink('playerFullscreenActive') @Watch('onMiniContextChanged') playerFullscreenActive: boolean = false;
  @StorageLink('bigImg') @Watch('onMiniContextChanged') bigImg: string = '';
  @StorageLink('dockWidth') dockWidth: string = 'auto';
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') dockHidden: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private miniExpanded: boolean = false;
  @State private draggingMini: boolean = false;
  @State private dragDeltaY: number = 0;

  private readonly miniBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly miniOrbModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly miniExpandedModifier: CommonModifier = new CommonModifier().clip(false);
  private collapseTimer: number = -1;
  private dragResetTimer: number = -1;
  private dragMoved: boolean = false;
  private dragStartBottom: number = 0;

  aboutToDisappear(): void {
    this.clearCollapseTimer();
    this.clearDragResetTimer();
  }

  private clearCollapseTimer(): void {
    if (this.collapseTimer >= 0) {
      clearTimeout(this.collapseTimer);
      this.collapseTimer = -1;
    }
  }

  private clearDragResetTimer(): void {
    if (this.dragResetTimer >= 0) {
      clearTimeout(this.dragResetTimer);
      this.dragResetTimer = -1;
    }
  }

  private onMiniContextChanged(): void {
    if (this.miniExpanded) {
      this.miniExpanded = false;
    }
    this.draggingMini = false;
    this.dragDeltaY = 0;
    this.dragMoved = false;
    this.clearCollapseTimer();
  }

  private scheduleAutoCollapse(): void {
    this.clearCollapseTimer();
    this.collapseTimer = setTimeout(() => {
      this.collapseTimer = -1;
      this.miniExpanded = false;
    }, MINI_AUTO_COLLAPSE_MS);
  }

  private openMiniExpanded(): void {
    this.miniExpanded = true;
    this.scheduleAutoCollapse();
  }

  private closeMiniExpanded(): void {
    this.clearCollapseTimer();
    if (this.miniExpanded) {
      this.miniExpanded = false;
    }
  }

  private shouldShow(): boolean {
    if (!this.audioActive || this.audioPlayerSheetOpen || this.playerFullscreenActive || this.bigImg !== '') {
      return false;
    }
    if (this.navTopRoute === 'player' || this.navTopRoute === 'story' || this.navTopRoute === 'login') {
      return false;
    }
    return true;
  }

  private resolvedBottomOffset(): number {
    const compact: boolean = isCompactWidth(this.winWidthVp) || (this.winHeightVp > 100 && this.winHeightVp < 460);
    if (this.navStackDepth > 0 || (this.dockAutoHide && this.dockHidden)) {
      return Math.max(10, this.bottomInset + 10);
    }
    const orbSize: number = (this.dockWidth === 'mini' || compact) ? 50 : 58;
    const dockMargin: number = resolveDockBottomMarginVp(this.bottomInset, compact, this.dockBottomOffsetVp);
    return dockMargin + orbSize + 10;
  }

  private progressRatio(): number {
    if (this.audioIsLive || this.audioDurMs <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.audioPosMs / this.audioDurMs));
  }

  private subtitleText(): string {
    if (this.audioError !== '') {
      return this.audioError;
    }
    if (this.audioBuffering) {
      return '正在缓冲音频...';
    }
    const artist: string = this.audioArtist !== '' ? this.audioArtist : 'BalaBala 音频';
    return artist + ' · ' + this.audioQualityLabel;
  }

  private barWidth(): number {
    const pad: number = resolvePagePad(this.winWidthVp);
    const avail: number = Math.max(260, this.winWidthVp - pad * 2);
    return Math.min(avail, 520);
  }

  private miniOrbSize(): number {
    const compact: boolean = isCompactWidth(this.winWidthVp) || (this.winHeightVp > 100 && this.winHeightVp < 460);
    if (compact) {
      return 48;
    }
    if (this.winWidthVp >= 600) {
      return 54;
    }
    return 52;
  }

  private miniRightMargin(): number {
    if (this.winWidthVp >= 600) {
      return Math.max(14, resolvePagePad(this.winWidthVp));
    }
    return isCompactWidth(this.winWidthVp) ? 10 : 12;
  }

  private miniExpandedWidth(): number {
    const rm: number = this.miniRightMargin();
    const maxAvail: number = Math.max(248, this.winWidthVp - rm * 2);
    const target: number = this.winWidthVp >= 600 ? 360 : (this.winWidthVp < 360 ? 304 : 336);
    return Math.min(maxAvail, target);
  }

  private miniSafeMinBottom(): number {
    if (this.navStackDepth > 0 || (this.dockAutoHide && this.dockHidden)) {
      return Math.max(18, this.bottomInset + 18);
    }
    return this.resolvedBottomOffset() + 8;
  }

  private miniSafeMaxBottom(): number {
    const minB: number = this.miniSafeMinBottom();
    const topClear: number = this.topInset + 76;
    const itemH: number = Math.max(this.miniOrbSize(), 56);
    return Math.max(minB, this.winHeightVp - topClear - itemH);
  }

  private miniResolvedBottom(): number {
    const minB: number = this.miniSafeMinBottom();
    const maxB: number = this.miniSafeMaxBottom();
    if (this.draggingMini) {
      return Math.max(minB, Math.min(maxB, Math.round(this.dragStartBottom - this.dragDeltaY)));
    }
    const ratio: number = Number.isFinite(this.audioMiniRightYRatio)
      ? Math.max(0, Math.min(1, this.audioMiniRightYRatio))
      : 0.12;
    const base: number = minB + (maxB - minB) * ratio;
    return Math.max(minB, Math.min(maxB, Math.round(base)));
  }

  private commitMiniDrag(): void {
    const minB: number = this.miniSafeMinBottom();
    const maxB: number = this.miniSafeMaxBottom();
    const finalB: number = Math.max(minB, Math.min(maxB, Math.round(this.dragStartBottom - this.dragDeltaY)));
    const ratio: number = maxB > minB ? (finalB - minB) / (maxB - minB) : 0.12;
    const didMove: boolean = this.dragMoved;
    this.draggingMini = false;
    this.dragDeltaY = 0;
    if (didMove) {
      Haptics.soft();
      PrefsStore.saveAudioMiniRightYRatio(ratio);
      this.clearDragResetTimer();
      this.dragResetTimer = setTimeout(() => {
        this.dragResetTimer = -1;
        this.dragMoved = false;
      }, 90);
    } else {
      this.dragMoved = false;
    }
  }

  private orbBadgeRingColor(): string {
    if (this.themeDark) {
      return this.pureBlackDark ? '#000000' : '#141820';
    }
    return '#FFFFFF';
  }

  private rightExpandTransition(): TransitionEffect {
    const enterAnim: AnimateParam = Motion.flagshipSnappy(0, this.animationSpeed);
    const startScaleX: number = Motion.isFlagship(this.motionMode) ? 0.72 : 0.88;
    const exitFade: AnimateParam = Motion.fadeOpts(110, this.animationSpeed);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation(Motion.fadeOpts(140, this.animationSpeed))
        .combine(TransitionEffect.scale({ x: startScaleX, y: 0.92, centerX: '100%', centerY: '50%' }).animation(enterAnim))
        .combine(TransitionEffect.translate({ x: Motion.isFlagship(this.motionMode) ? 10 : 4 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation(exitFade)
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.94, centerX: '100%', centerY: '50%' })
          .animation(exitFade))
    );
  }

  @Builder
  miniBarCapsule() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 10 }) {
        // 左侧圆角专辑封面 + 播放状态呼吸环
        Stack({ alignContent: Alignment.Center }) {
          if (this.audioCover !== '') {
            Image(this.audioCover)
              .width(40)
              .height(40)
              .borderRadius(20)
              .objectFit(ImageFit.Cover)
          } else {
            Row()
              .width(40)
              .height(40)
              .borderRadius(20)
              .backgroundColor(Tokens.surface3)
          }
          if (this.audioPlaying) {
            Row()
              .width(16)
              .height(16)
              .borderRadius(8)
              .backgroundColor('#B30B0D12')
            SymbolGlyph($r('sys.symbol.music_fill'))
              .fontSize(10)
              .maxFontScale(1.15)
              .fontColor(['#FFFFFF'])
          }
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .flexShrink(0)
        .border({
          width: 1.5,
          color: this.audioPlaying
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : (this.hdsOn && this.materialQuality !== 'smooth'
              ? (this.themeDark ? '#38FFFFFF' : '#24000000')
              : Tokens.line)
        })

        // 中部曲名与副标题（高强度原生光感开启自动反色时跟随系统反色资源，经典/低强度固定高对比色）
        Column({ space: 2 }) {
          Text(this.audioTitle !== '' ? this.audioTitle : '未命名音频')
            .fontSize(13.5)
            .maxFontScale(1.18)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.subtitleText())
            .fontSize(11)
            .maxFontScale(1.15)
            .fontColor(this.audioError !== ''
              ? Tokens.err
              : Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        // 右侧播控按钮组（播放/暂停 · 下一首 · 关闭）
        Row({ space: 4 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.audioBuffering) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            } else {
              SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(17)
                .maxFontScale(1.15)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                .symbolEffect(Motion.replaceEffect(), this.audioPlaying ? 1 : 0)
            }
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            Haptics.tap();
            AudioPlayerManager.shared().togglePlayPause();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(16)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            Haptics.tap();
            void AudioPlayerManager.shared().playNext(false);
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            Haptics.soft();
            AudioPlayerManager.shared().stopAndDismiss();
          })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 8, right: 10 })
      .alignItems(VerticalAlign.Center)

      // 底部极细播放进度指示条
      if (!this.audioIsLive && this.audioDurMs > 0) {
        Row() {
          Row() {
            Row()
              .width(String(Math.max(2, Math.round(this.progressRatio() * 1000) / 10)) + '%')
              .height(2.5)
              .borderRadius(1.25)
              .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          }
          .width('100%')
          .height(2.5)
          .borderRadius(1.25)
          .backgroundColor(this.hdsOn && this.materialQuality !== 'smooth'
            ? (this.themeDark ? '#2EFFFFFF' : '#1F000000')
            : Tokens.line)
          .clip(true)
        }
        .width('100%')
        .height(2.5)
        .padding({ left: 28, right: 28 })
        .margin({ bottom: 2 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .onClick(() => {
      Haptics.tap();
      AppStorage.setOrCreate('audioPlayerSheetOpen', true);
    })
  }

  @Builder
  rightMiniOrb() {
    Stack({ alignContent: Alignment.Center }) {
      // 环形播放进度（非直播且已知时长时实时描边）
      if (!this.audioIsLive && this.audioDurMs > 0) {
        Progress({
          value: Math.round(this.progressRatio() * 1000),
          total: 1000,
          type: ProgressType.Ring
        })
          .width(this.miniOrbSize() - 4)
          .height(this.miniOrbSize() - 4)
          .color(this.audioError !== '' ? Tokens.err : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
          .backgroundColor(this.hdsOn && this.materialQuality !== 'smooth'
            ? (this.themeDark ? '#33FFFFFF' : '#1F000000')
            : Tokens.line)
          .style({ strokeWidth: 2.2, shadow: false })
          .hitTestBehavior(HitTestMode.None)
      }

      // 中央圆形专辑封面（无封面时展示主题耳机占位）
      Stack({ alignContent: Alignment.Center }) {
        if (this.audioCover !== '') {
          Image(this.audioCover)
            .width(this.miniOrbSize() - 10)
            .height(this.miniOrbSize() - 10)
            .borderRadius((this.miniOrbSize() - 10) / 2)
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(18)
              .maxFontScale(1.12)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(this.miniOrbSize() - 10)
          .height(this.miniOrbSize() - 10)
          .borderRadius((this.miniOrbSize() - 10) / 2)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
        }

        if (this.audioBuffering) {
          Stack({ alignContent: Alignment.Center }) {
            LoadingProgress()
              .width(15)
              .height(15)
              .color('#FFFFFF')
          }
          .width(24)
          .height(24)
          .borderRadius(12)
          .backgroundColor('#990B0D12')
        } else if (this.audioError !== '') {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
              .fontSize(13)
              .maxFontScale(1.1)
              .fontColor(['#FFFFFF'])
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#CCEF4444')
        } else if (!this.audioPlaying) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(11)
              .maxFontScale(1.1)
              .fontColor(['#FFFFFF'])
              .margin({ left: 1.5 })
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#990B0D12')
        }
      }
      .width(this.miniOrbSize() - 10)
      .height(this.miniOrbSize() - 10)
      .borderRadius((this.miniOrbSize() - 10) / 2)
      .border({
        width: (this.audioIsLive || this.audioDurMs <= 0) ? 1.5 : 0,
        color: this.audioError !== ''
          ? Tokens.err
          : (this.audioPlaying
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : (this.hdsOn && this.materialQuality !== 'smooth'
              ? (this.themeDark ? '#38FFFFFF' : '#24000000')
              : Tokens.line))
      })
      .hitTestBehavior(HitTestMode.None)

      // 正在播放时的右下角主题音符小徽标（保持封面主体清晰可辨）
      if (this.audioPlaying && !this.audioBuffering && this.audioError === '') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.music_fill'))
            .fontSize(8.5)
            .maxFontScale(1.08)
            .fontColor([Tokens.accentInk])
        }
        .width(16)
        .height(16)
        .borderRadius(8)
        .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        .border({ width: 1.5, color: this.orbBadgeRingColor() })
        .position({ x: this.miniOrbSize() - 17, y: this.miniOrbSize() - 17 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.miniOrbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  rightMiniExpandedCapsule() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 6 }) {
        // 左侧封面与曲目信息区：点击进入全屏音乐台并自动收起悬浮条
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.audioCover !== '') {
              Image(this.audioCover)
                .width(36)
                .height(36)
                .borderRadius(18)
                .objectFit(ImageFit.Cover)
            } else {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.headphones'))
                  .fontSize(16)
                  .maxFontScale(1.1)
                  .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
            }
            if (this.audioPlaying) {
              Row()
                .width(14)
                .height(14)
                .borderRadius(7)
                .backgroundColor('#B30B0D12')
              SymbolGlyph($r('sys.symbol.music_fill'))
                .fontSize(9)
                .maxFontScale(1.1)
                .fontColor(['#FFFFFF'])
            }
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .flexShrink(0)
          .border({
            width: 1.4,
            color: this.audioPlaying
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : (this.hdsOn && this.materialQuality !== 'smooth'
                ? (this.themeDark ? '#38FFFFFF' : '#24000000')
                : Tokens.line)
          })

          Column({ space: 1.5 }) {
            Text(this.audioTitle !== '' ? this.audioTitle : '未命名音频')
              .fontSize(13)
              .maxFontScale(1.16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.subtitleText())
              .fontSize(10.5)
              .maxFontScale(1.14)
              .fontColor(this.audioError !== ''
                ? Tokens.err
                : Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .height('100%')
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          Haptics.tap();
          this.closeMiniExpanded();
          AppStorage.setOrCreate('audioPlayerSheetOpen', true);
        })

        // 右侧播控按钮组（播放/暂停 · 下一首 · 关闭 · 收起至右侧）
        Row({ space: 2 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.audioBuffering) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            } else {
              SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(16)
                .maxFontScale(1.14)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                .symbolEffect(Motion.replaceEffect(), this.audioPlaying ? 1 : 0)
            }
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText(this.audioPlaying ? '暂停播放' : '继续播放')
          .onClick(() => {
            Haptics.tap();
            this.scheduleAutoCollapse();
            AudioPlayerManager.shared().togglePlayPause();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(15)
              .maxFontScale(1.14)
              .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText('下一首')
          .onClick(() => {
            Haptics.tap();
            this.scheduleAutoCollapse();
            void AudioPlayerManager.shared().playNext(false);
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(12)
              .maxFontScale(1.14)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText('停止并关闭音频播放')
          .onClick(() => {
            Haptics.soft();
            this.closeMiniExpanded();
            AudioPlayerManager.shared().stopAndDismiss();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .maxFontScale(1.14)
              .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)])
          }
          .id('audio_mini_collapse_btn')
          .width(26)
          .height(26)
          .borderRadius(13)
          .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#12000000')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText('收起为右侧迷你悬浮球')
          .onClick(() => {
            Haptics.soft();
            this.closeMiniExpanded();
          })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 8, right: 6 })
      .alignItems(VerticalAlign.Center)

      // 底部极细播放进度指示条
      if (!this.audioIsLive && this.audioDurMs > 0) {
        Row() {
          Row() {
            Row()
              .width(String(Math.max(2, Math.round(this.progressRatio() * 1000) / 10)) + '%')
              .height(2.5)
              .borderRadius(1.25)
              .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          }
          .width('100%')
          .height(2.5)
          .borderRadius(1.25)
          .backgroundColor(this.hdsOn && this.materialQuality !== 'smooth'
            ? (this.themeDark ? '#2EFFFFFF' : '#1F000000')
            : Tokens.line)
          .clip(true)
        }
        .width('100%')
        .height(2.5)
        .padding({ left: 24, right: 24 })
        .margin({ bottom: 2 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .id('audio_mini_right_expanded')
    .width('100%')
    .height('100%')
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .gesture(
      PanGesture({ direction: PanDirection.Right, distance: 12 })
        .onActionEnd((e: GestureEvent) => {
          if (e.offsetX > 32) {
            Haptics.soft();
            this.closeMiniExpanded();
          }
        })
    )
  }

  build() {
    if (this.shouldShow()) {
      if (this.audioMiniRightMode) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          // 展开态下点击外部任意空白区域即刻收起为右侧迷你球，收起态不挂载以 100% 透传页面触控
          if (this.miniExpanded) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.Block)
              .onClick(() => {
                this.closeMiniExpanded();
              })
          }

          if (this.miniExpanded) {
            Stack() {
              Tabs({ barPosition: BarPosition.End, barModifier: this.miniExpandedModifier }) {
                TabContent() {
                  Column()
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                }
                .tabBar(this.rightMiniExpandedCapsule())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width('100%')
              .height('100%')
              .clip(false)
              .expandSafeArea([], [])
              .backgroundColor(Color.Transparent)
            }
            .width(this.miniExpandedWidth())
            .height(56)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
            .margin({ right: this.miniRightMargin(), bottom: this.miniResolvedBottom() })
            .animation(Motion.isFlagship(this.motionMode) ? Motion.baseElastic(0, this.animationSpeed) : Motion.readingOpts(this.animationSpeed))
            .transition(this.rightExpandTransition())
          } else {
            Stack() {
              Tabs({ barPosition: BarPosition.End, barModifier: this.miniOrbModifier }) {
                TabContent() {
                  Column()
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                }
                .tabBar(this.rightMiniOrb())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width('100%')
              .height('100%')
              .clip(false)
              .expandSafeArea([], [])
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
            }
            .id('audio_mini_right_orb')
            .width(this.miniOrbSize())
            .height(this.miniOrbSize())
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Block)
            .accessibilityText(this.audioTitle !== ''
              ? ('音频悬浮球，' + this.audioTitle + '，点击展开播控，上下拖动调整位置')
              : '音频悬浮球，点击展开播控，上下拖动调整位置')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
            .scale({ x: this.draggingMini ? 1.07 : 1.0, y: this.draggingMini ? 1.07 : 1.0 })
            .margin({ right: this.miniRightMargin(), bottom: this.miniResolvedBottom() })
            .animation(this.draggingMini
              ? undefined
              : (Motion.isFlagship(this.motionMode) ? Motion.baseElastic(0, this.animationSpeed) : Motion.readingOpts(this.animationSpeed)))
            .transition(Motion.fabTransition(this.motionMode, this.animationSpeed))
            .gesture(
              GestureGroup(
                GestureMode.Exclusive,
                PanGesture({ direction: PanDirection.Vertical, distance: 6 })
                  .onActionStart(() => {
                    this.draggingMini = true;
                    this.dragMoved = false;
                    this.dragStartBottom = this.miniResolvedBottom();
                    this.dragDeltaY = 0;
                  })
                  .onActionUpdate((e: GestureEvent) => {
                    if (Math.abs(e.offsetY) > 4) {
                      this.dragMoved = true;
                    }
                    this.dragDeltaY = e.offsetY;
                  })
                  .onActionEnd(() => {
                    this.commitMiniDrag();
                  })
                  .onActionCancel(() => {
                    this.draggingMini = false;
                    this.dragDeltaY = 0;
                    this.dragMoved = false;
                  }),
                TapGesture({ count: 1 })
                  .onAction(() => {
                    if (this.dragMoved || this.draggingMini) {
                      return;
                    }
                    Haptics.tap();
                    this.openMiniExpanded();
                  })
              )
            )
          }
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(this.miniExpanded ? HitTestMode.Default : HitTestMode.None)
      } else {
        Stack({ alignContent: Alignment.Bottom }) {
          // 紧贴迷你音频条尺寸的横向 Tabs BarPosition.End 承载宿主：与下方 Dock 共享 API 26 原生 ImmersiveMaterial 液态折射作用域
          Stack() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.miniBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.miniBarCapsule())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height('100%')
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .width(this.barWidth())
          .height(56)
          .clip(false)
          .backgroundColor(Color.Transparent)
          .margin({ bottom: this.resolvedBottomOffset() })
          .animation(Motion.isFlagship(this.motionMode) ? Motion.baseElastic(0, this.animationSpeed) : Motion.readingOpts(this.animationSpeed))
          .transition(Motion.pillFloatTransition(this.animationSpeed))
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
  }
}
