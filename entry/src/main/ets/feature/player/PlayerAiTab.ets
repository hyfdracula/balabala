import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { AiFlowGlow } from '../../common/MotionWidgets';
import { SlidingSegment } from '../../common/SlidingSegment';
import { Tokens } from '../../common/Tokens';
import { AiOutlinePart, SubtitleCue } from '../../common/Types';
import { AiSubtitleChatView } from '../ai/AiChatSheet';
import { AI_SUB_TABS } from './PlayerModels';

/** 播放页 AI 总结与字幕多轮问答 Tab */
@Component
export struct PlayerAiTabView {
  @Prop isPanelImmersive: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop contentTopPad: number = 0;
  @Prop bottomInset: number = 0;

  @Prop aiSubMode: string = 'summary';
  @Prop hasAiSummary: boolean = false;
  @Prop aiSummaryText: string = '';
  @Prop aiSummaryOutline: AiOutlinePart[] = [];
  @Prop aiSummarySource: string = '';
  @Prop hasCustomAiApi: boolean = false;
  @Prop aiSummaryEnabled: boolean = true;
  @Prop aiPreferOfficial: boolean = true;
  @Prop aiModelName: string = '';
  @Prop aiLoading: boolean = false;
  @Prop aiLoadingHint: string = '';
  @Prop aiError: string = '';

  @Prop currentBvid: string = '';
  @Prop videoTitle: string = '';
  @Prop videoDesc: string = '';
  @Prop subtitleCues: SubtitleCue[] = [];
  @Prop aiTranscriptSource: string = '';
  @Prop hasOfficialSubtitleTracks: boolean = false;
  @Prop asrAvailable: boolean = false;
  @Prop asrEnabled: boolean = false;
  @Prop asrKeyMissing: boolean = false;
  @Prop subtitleAllowedForAi: boolean = true;
  @Prop asrLoading: boolean = false;
  @Prop asrStatusHint: string = '';

  onSelectSubMode: (id: string) => void = () => {};
  onLoadAiSummary: () => void = () => {};
  onUseCustomAiSummary: () => void = () => {};
  onSeekSecFromChat: (sec: number) => void = () => {};
  onSeekSecFromOutline: (sec: number) => void = () => {};
  onOpenAiSettings: () => void = () => {};
  onPrepareTranscript: () => Promise<SubtitleCue[]> = async () => [];

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  private aiSourceSummaryLabel(): string {
    const model: string = this.aiModelName.trim() !== '' ? this.aiModelName.trim() : '自定义模型';
    if (!this.hasCustomAiApi) {
      return 'B 站官方总结（免费）';
    }
    if (this.aiPreferOfficial) {
      return '优先 B 站官方 · 兜底 ' + model;
    }
    return '自定义模型 · ' + model;
  }

  build() {
    Column() {
      if (!this.isPanelImmersive) {
        Row() {
          SlidingSegment({
            options: AI_SUB_TABS,
            selected: this.aiSubMode,
            compact: true,
            onSelect: (id: string) => {
              this.onSelectSubMode(id);
            }
          })
          Blank()
          if (this.aiSubMode === 'summary' && this.hasAiSummary && !this.aiLoading) {
            Text('重新总结')
              .fontSize(11)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.onLoadAiSummary();
              })
          }
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: 4 })
      }

      if (this.aiSubMode === 'chat') {
        AiSubtitleChatView({
          bvid: this.currentBvid,
          title: this.videoTitle,
          desc: this.videoDesc,
          subtitleCues: this.subtitleCues,
          transcriptSource: this.aiTranscriptSource,
          hasOfficialSubtitleTracks: this.hasOfficialSubtitleTracks,
          asrAvailable: this.asrAvailable,
          asrEnabled: this.asrEnabled,
          asrKeyMissing: this.asrKeyMissing,
          subtitleAllowedForAi: this.subtitleAllowedForAi,
          asrLoading: this.asrLoading,
          asrStatusHint: this.asrStatusHint,
          bottomInset: this.bottomInset,
          contentTopPad: this.contentTopPad,
          isPanelImmersive: this.isPanelImmersive,
          onSeekSec: (sec: number) => {
            this.onSeekSecFromChat(sec);
          },
          onOpenSettings: () => {
            this.onOpenAiSettings();
          },
          onPrepareTranscript: async (): Promise<SubtitleCue[]> => {
            return await this.onPrepareTranscript();
          }
        })
          .layoutWeight(1)
          .width('100%')
      } else {
        Scroll() {
          Column({ space: 12 }) {
            if (this.aiLoading) {
              Stack({ alignContent: Alignment.Center }) {
                AiFlowGlow({ radius: Tokens.rCard })
                Column({ space: 10 }) {
                  LoadingProgress().width(30).height(30).color(Tokens.accent)
                  Text(this.aiLoadingHint !== '' ? this.aiLoadingHint : '正在获取视频 AI 总结与章节要点...')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                }
                .width('100%')
                .padding(this.isCompactHeight
                  ? { top: 16, bottom: 16, left: 16, right: 16 }
                  : { top: 56, bottom: 56, left: 20, right: 20 })
                .alignItems(HorizontalAlign.Center)
              }
              .width('100%')
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)
            } else if (this.hasAiSummary) {
              Column({ space: 8 }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.wand_and_stars'))
                    .fontSize(17)
                    .fontColor([Tokens.accent])
                  Text('一句话核心结论')
                    .fontSize(Tokens.fsSub)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                  if (this.aiSummarySource === 'official' || this.aiSummarySource === 'custom') {
                    Text(this.aiSummarySource === 'official' ? 'B站官方' : '自定义模型')
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                  }
                  Blank()
                  if (this.aiSummarySource === 'official' && this.hasCustomAiApi) {
                    Text('改用 API')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.dim)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .onClick(() => {
                        Haptics.tap();
                        this.onUseCustomAiSummary();
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text(this.aiSummaryText)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .lineHeight(22)
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Tokens.accentTintCard)
              .border({ width: 1, color: Tokens.accentTintBorder })
              .alignItems(HorizontalAlign.Start)

              ForEach(this.aiSummaryOutline, (part: AiOutlinePart, idx: number) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Text(Format.duration(part.timestamp))
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.accent)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                    Text(part.title)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .layoutWeight(1)
                  }
                  .width('100%')

                  ForEach(part.points, (pt: string, pi: number) => {
                    Row({ space: 7 }) {
                      Row()
                        .width(4)
                        .height(4)
                        .borderRadius(2)
                        .backgroundColor(Tokens.accent)
                        .margin({ top: 8 })
                      Text(pt)
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim)
                        .lineHeight(20)
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                  }, (_pt: string, pi: number) => idx + '_' + pi)
                }
                .width('100%')
                .padding(14)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .alignItems(HorizontalAlign.Start)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  Haptics.tick();
                  this.onSeekSecFromOutline(part.timestamp);
                })
              }, (part: AiOutlinePart, idx: number) => part.title + '_' + idx)
            } else if (!this.aiSummaryEnabled) {
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(16)
                      .fontColor([Tokens.dim2])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(Tokens.surface2)

                  Column({ space: 2 }) {
                    Text('AI 总结已关闭')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Text('可在设置中随时重新开启')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text('已在「设置 / AI 总结」中关闭，当前不会读取字幕或调用模型。')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                  .lineHeight(20)
                  .width('100%')

                Row() {
                  Text('前往 AI 设置')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 18, right: 18, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      this.onOpenAiSettings();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(this.isCompactHeight ? 14 : 16)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(HorizontalAlign.Start)
            } else {
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(16)
                      .fontColor([Tokens.accent])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(Tokens.accentSoft)

                  Column({ space: 2 }) {
                    Text(this.aiError !== '' ? 'AI 总结未完成' : 'AI 视频总结')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Text(this.aiSourceSummaryLabel())
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.gearshape'))
                      .fontSize(15)
                      .fontColor([Tokens.dim])
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(Tokens.surface2)
                  .accessibilityText('AI 总结设置')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onOpenAiSettings();
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(Tokens.lineSoft)

                Text(this.aiError !== ''
                  ? this.aiError
                  : (this.hasCustomAiApi
                    ? '默认手动触发，进入本页不会自动调用模型或消耗 Token。确认需要后再点击下方按钮生成核心摘要与章节时间轴。'
                    : '默认手动触发，进入本页不会自动发起请求。点击下方按钮获取该视频的 AI 核心摘要与章节时间轴。'))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                  .lineHeight(20)
                  .width('100%')

                Row({ space: 6 }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor((this.subtitleCues.length > 0 || this.asrAvailable || (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi))
                      ? Tokens.ok
                      : Tokens.dim2)
                  Text(this.subtitleCues.length > 0
                    ? (this.aiTranscriptSource === 'asr'
                      ? ('已就绪 ' + this.subtitleCues.length + ' 段语音转写文稿')
                      : ('已就绪 ' + this.subtitleCues.length + ' 条字幕'))
                    : (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi
                      ? '已检测到官方字幕，生成时自动读取'
                      : (this.asrAvailable
                        ? '已启用语音转写兜底，无官方字幕时自动转写'
                        : '生成时按需读取官方总结或字幕')))
                    .fontSize(Tokens.fsCaption)
                    .fontColor((this.subtitleCues.length > 0 || this.asrAvailable || (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi))
                      ? Tokens.ok
                      : Tokens.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 10 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(14)
                      .fontColor([Tokens.accentInk])
                    Text(this.aiError !== '' ? '重新生成总结' : '生成总结')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accentInk)
                      .maxLines(1)
                  }
                  .padding({ left: 18, right: 18, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onLoadAiSummary();
                  })

                  if (this.aiError !== '') {
                    Text(this.hasCustomAiApi ? '前往 AI 总结设置' : '配置模型')
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onOpenAiSettings();
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding(this.isCompactHeight ? 14 : 16)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(HorizontalAlign.Start)
            }
            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.isPanelImmersive ? this.contentTopPad : 6 })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
  }
}
