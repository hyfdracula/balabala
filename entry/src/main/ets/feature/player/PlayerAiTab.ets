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
  @Prop aiLoading: boolean = false;
  @Prop aiLoadingHint: string = '';
  @Prop aiError: string = '';

  @Prop currentBvid: string = '';
  @Prop videoTitle: string = '';
  @Prop videoDesc: string = '';
  @Prop subtitleCues: SubtitleCue[] = [];

  onSelectSubMode: (id: string) => void = () => {};
  onLoadAiSummary: () => void = () => {};
  onUseCustomAiSummary: () => void = () => {};
  onSeekSecFromChat: (sec: number) => void = () => {};
  onSeekSecFromOutline: (sec: number) => void = () => {};
  onOpenAiSettings: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;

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
          onSeekSec: (sec: number) => {
            this.onSeekSecFromChat(sec);
          },
          onOpenSettings: () => {
            this.onOpenAiSettings();
          }
        })
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.isPanelImmersive ? this.contentTopPad : 0 })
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
            } else {
              Column({ space: 12 }) {
                Text(this.aiError !== '' ? this.aiError : '点击下方按钮读取该视频的 AI 总结与章节时间轴')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
                  .textAlign(TextAlign.Center)
                Text('立即获取 AI 总结')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 20, right: 20, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.tap();
                    this.onLoadAiSummary();
                  })
                if (this.aiError !== '') {
                  Text('前往 AI 总结设置')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .onClick(() => {
                      Haptics.tap();
                      this.onOpenAiSettings();
                    })
                }
              }
              .width('100%')
              .padding(this.isCompactHeight
                ? { top: 16, bottom: 16, left: 16, right: 16 }
                : { top: 64, bottom: 64, left: 24, right: 24 })
              .alignItems(HorizontalAlign.Center)
            }
            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.isPanelImmersive ? this.contentTopPad : 6 })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
  }
}
