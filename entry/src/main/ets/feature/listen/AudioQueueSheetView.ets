import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AudioTrackItem } from '../../common/Types';
import {
  AudioLoopMode,
  audioLoopModeLabel,
  audioLoopModeToast,
  isAudioLoopModeHighlighted,
  normalizeAudioLoopMode
} from '../../core/player/AudioLoopModeRules';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { formatAudioUpSourceQueueStatus } from './ListenUpSourceRules';
import {
  buildEpisodeLocateSig,
  resolveEpisodeDisplayIndex,
  resolveEpisodeInitialIndex,
  shouldScrollToEpisodeLocate
} from '../player/PlayerEpisodeLocateHelpers';

/**
 * 华为音乐风格当前播放列表半模态内容组件：
 * - 供全局迷你播控条（底部条 / 右侧展开胶囊）与全屏音频台复用；
 * - 顶栏提供曲目数、一键切换播放模式（列表循环 / 单曲循环 / 随机播放 / 顺序播放 / 播完暂停）与清空按钮；
 * - 列表自动定位当前播放曲目，支持单曲封面缩略图、正在播放高亮态、一键切歌与单条移出。
 */
@Component
export struct AudioQueueSheetView {
  @Prop idPrefix: string = 'audio_mini_queue';
  @Prop showPadding: boolean = true;
  onClose: () => void = () => {};

  @StorageLink('audioTrackKey') @Watch('onTrackOrQueueChanged') audioTrackKey: string = '';
  @StorageLink('audioQueueRev') @Watch('onTrackOrQueueChanged') audioQueueRev: number = 0;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink(StorageKeys.AUDIO_LOOP_MODE) audioLoopMode: string = 'list';
  @StorageLink(StorageKeys.AUDIO_UP_SOURCE_LABEL) audioUpSourceLabel: string = '';
  @StorageLink(StorageKeys.AUDIO_UP_SOURCE_LOADING_MORE) audioUpSourceLoadingMore: boolean = false;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private queueList: AudioTrackItem[] = [];
  @State private currentIdx: number = -1;

  private readonly listScroller: ListScroller = new ListScroller();
  private listReady: boolean = false;
  private lastLocatedSig: string = '';
  private locateTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.listReady = false;
    this.lastLocatedSig = '';
    this.syncQueue();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearLocateTimer();
    this.listReady = false;
    this.lastLocatedSig = '';
  }

  private clearLocateTimer(): void {
    if (this.locateTimer >= 0) {
      clearTimeout(this.locateTimer);
      this.locateTimer = -1;
    }
  }

  private onTrackOrQueueChanged(): void {
    this.syncQueue();
    this.scheduleLocate(true);
  }

  private syncQueue(): void {
    const mgr: AudioPlayerManager = AudioPlayerManager.shared();
    this.queueList = mgr.getQueue();
    this.currentIdx = mgr.getCurrentIndex();
  }

  private queueInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.currentIdx, this.queueList.length, false, 1);
  }

  private scheduleLocate(smooth: boolean): void {
    this.clearLocateTimer();
    this.locateTimer = setTimeout(() => {
      this.locateTimer = -1;
      this.locateCurrent(smooth);
    }, 16);
  }

  private locateCurrent(smooth: boolean): void {
    if (this.disposed || !this.listReady) {
      return;
    }
    const total: number = this.queueList.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.currentIdx, total, false);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(this.audioTrackKey, this.currentIdx, this.audioQueueRev, displayIdx, total);
    if (!shouldScrollToEpisodeLocate(sig, this.lastLocatedSig, displayIdx, total)) {
      this.lastLocatedSig = sig;
      return;
    }
    try {
      this.listScroller.scrollToIndex(
        displayIdx,
        smooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedSig = sig;
    } catch (_e) {
    }
  }

  private loopIcon(): Resource {
    const m: AudioLoopMode = normalizeAudioLoopMode(this.audioLoopMode);
    if (m === 'single') {
      return $r('sys.symbol.repeat_1');
    }
    if (m === 'random') {
      return $r('sys.symbol.shuffle');
    }
    if (m === 'order') {
      return $r('sys.symbol.order_play');
    }
    if (m === 'pause') {
      return $r('sys.symbol.pause_circle');
    }
    return $r('sys.symbol.repeat');
  }

  private loopText(): string {
    return audioLoopModeLabel(this.audioLoopMode);
  }

  build() {
    Column({ space: 10 }) {
      // 顶栏：标题 + 数量徽标 + 循环模式切换 + 清空
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text('当前播放列表')
            .fontSize(Tokens.fsSection)
            .maxFontScale(1.18)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text(String(this.queueList.length))
            .fontSize(11.5)
            .maxFontScale(1.12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
        }
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)

        // 播放模式快捷切换胶囊（对齐华为音乐播放列表顶栏，全 5 态同步）
        Row({ space: 4 }) {
          SymbolGlyph(this.loopIcon())
            .fontSize(13.5)
            .maxFontScale(1.12)
            .fontColor([isAudioLoopModeHighlighted(this.audioLoopMode)
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Tokens.dim])
          Text(this.loopText())
            .fontSize(12)
            .maxFontScale(1.12)
            .fontWeight(FontWeight.Medium)
            .fontColor(isAudioLoopModeHighlighted(this.audioLoopMode)
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Tokens.fg)
        }
        .id(this.idPrefix + '_loop_btn')
        .accessibilityText('切换播放模式，当前' + this.loopText())
        .height(30)
        .padding({ left: 10, right: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(isAudioLoopModeHighlighted(this.audioLoopMode) ? Tokens.accentSoft : Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          const nextMode: AudioLoopMode = AudioPlayerManager.shared().cycleLoopMode();
          Toast.playerInfo(audioLoopModeToast(nextMode));
        })

        if (this.queueList.length > 0) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.trash'))
              .fontSize(13)
              .maxFontScale(1.12)
              .fontColor([Tokens.dim])
            Text('清空')
              .fontSize(12)
              .maxFontScale(1.12)
              .fontColor(Tokens.dim)
          }
          .id(this.idPrefix + '_clear_btn')
          .height(30)
          .padding({ left: 9, right: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.onClose();
            AudioPlayerManager.shared().clearQueue();
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.audioUpSourceLabel !== '' && this.queueList.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.headphones'))
            .fontSize(12.5)
            .maxFontScale(1.12)
            .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            .flexShrink(0)
          Text(this.audioUpSourceLabel)
            .fontSize(11.5)
            .maxFontScale(1.12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(formatAudioUpSourceQueueStatus(this.audioLoopMode, this.audioUpSourceLoadingMore))
            .fontSize(10.5)
            .maxFontScale(1.1)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .flexShrink(0)
        }
        .id(this.idPrefix + '_up_source_banner')
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.accentSoft)
        .alignItems(VerticalAlign.Center)
      }

      if (this.queueList.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.music_note_list'))
            .fontSize(34)
            .fontColor([Tokens.dim2])
          Text('当前播放列表为空')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.dim)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 6, initialIndex: this.queueInitialIndex(), scroller: this.listScroller }) {
          ForEach(this.queueList, (tr: AudioTrackItem, idx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                // 左侧封面缩略图 + 当前播放音符角标
                Stack({ alignContent: Alignment.Center }) {
                  if (tr.cover !== '') {
                    Image(tr.cover)
                      .width(36)
                      .height(36)
                      .borderRadius(8)
                      .objectFit(ImageFit.Cover)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.headphones'))
                        .fontSize(15)
                        .fontColor([idx === this.currentIdx
                          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                          : Tokens.dim2])
                    }
                    .width(36)
                    .height(36)
                    .borderRadius(8)
                    .backgroundColor(Tokens.surface3)
                  }
                  if (idx === this.currentIdx) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.audioPlaying ? $r('sys.symbol.music_fill') : $r('sys.symbol.pause_fill'))
                        .fontSize(13)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(36)
                    .height(36)
                    .borderRadius(8)
                    .backgroundColor('#7A0B0D12')
                  }
                }
                .width(36)
                .height(36)
                .flexShrink(0)

                Column({ space: 2 }) {
                  Text(tr.title !== '' ? tr.title : '未命名音频')
                    .fontSize(13.5)
                    .maxFontScale(1.16)
                    .fontWeight(idx === this.currentIdx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(idx === this.currentIdx
                      ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      : Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Row({ space: 5 }) {
                    if (idx === this.currentIdx) {
                      Text(this.audioPlaying ? '播放中' : '已暂停')
                        .fontSize(10)
                        .maxFontScale(1.1)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                        .flexShrink(0)
                    }
                    Text((tr.artist !== '' ? tr.artist : 'BalaBala 音频') +
                      (tr.durationSec > 0 ? (' · ' + Format.duration(tr.durationSec)) : ''))
                      .fontSize(11.5)
                      .maxFontScale(1.12)
                      .fontColor(Tokens.dim)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .alignItems(HorizontalAlign.Start)

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(13)
                    .fontColor([Tokens.dim2])
                }
                .id(this.idPrefix + '_remove_' + String(idx))
                .width(28)
                .height(28)
                .borderRadius(14)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                .accessibilityText('从播放列表移出')
                .onClick(() => {
                  Haptics.soft();
                  AudioPlayerManager.shared().removeQueueAt(idx);
                })
              }
              .id(this.idPrefix + '_item_' + String(idx))
              .width('100%')
              .padding({ left: 8, right: 6, top: 7, bottom: 7 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(idx === this.currentIdx ? Tokens.accentTintCard : Tokens.surface2)
              .border({
                width: idx === this.currentIdx ? 1 : 0,
                color: Tokens.accentTintBorder
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onClick(() => {
                Haptics.tap();
                void AudioPlayerManager.shared().jumpToIndex(idx);
              })
            }
          }, (tr: AudioTrackItem, idx: number) => 'aq_item_' + tr.key + '_' + String(idx))
        }
        .id(this.idPrefix + '_list')
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            this.listReady = true;
            this.locateCurrent(false);
          }
        })
        .onDisAppear(() => {
          this.listReady = false;
          this.lastLocatedSig = '';
        })
      }
    }
    .id(this.idPrefix + '_sheet')
    .width('100%')
    .height('100%')
    .padding(this.showPadding
      ? { left: 16, right: 16, top: 16, bottom: Math.max(18, this.bottomInset + 12) }
      : { left: 0, right: 0, top: 0, bottom: 0 })
  }
}
