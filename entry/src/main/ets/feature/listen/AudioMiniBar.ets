import { CommonModifier } from '@kit.ArkUI';
import { isCompactWidth, resolvePagePad } from '../../common/Adaptive';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';

/**
 * 全局悬浮迷你音频播放条（挂载于 Index 根页面顶层，脱离视频播放页独立常驻）：
 * - 在主外壳页面自动悬停于底栏胶囊正上方（底栏自动隐藏时平滑下沉贴底）；
 * - 进入视频播放页、Story 竖屏连刷、全屏或大图预览时自动隐退，绝不遮挡画面与操控；
 * - 完整兼容沉浸光感液态玻璃与经典实色双皮肤、深浅色与 AMOLED 纯黑。
 */
@Component
export struct AudioMiniBar {
  @StorageLink('audioActive') audioActive: boolean = false;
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
  @StorageLink('audioPlayerSheetOpen') audioPlayerSheetOpen: boolean = false;

  @StorageLink('navStackDepth') navStackDepth: number = 0;
  @StorageLink('navTopRoute') navTopRoute: string = '';
  @StorageLink('playerFullscreenActive') playerFullscreenActive: boolean = false;
  @StorageLink('bigImg') bigImg: string = '';
  @StorageLink('dockWidth') dockWidth: string = 'auto';
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') dockHidden: boolean = false;

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  private readonly miniBarModifier: CommonModifier = new CommonModifier().clip(false);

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
    const dockMargin: number = compact ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 10);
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

  build() {
    if (this.shouldShow()) {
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
        .animation(Motion.isFlagship(this.motionMode) ? Motion.baseElastic() : Motion.readingOpts())
        .transition(Motion.pillFloatTransition())
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
