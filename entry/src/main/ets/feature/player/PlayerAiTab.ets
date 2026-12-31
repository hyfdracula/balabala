import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { extractFirstTimestampSec, MarkdownTextView, stripLeadingTimestamp } from '../../common/MarkdownText';
import { shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { Mat } from '../../common/Mat';
import { AiFlowGlow } from '../../common/MotionWidgets';
import { SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AiOutlinePart, AiOutlinePoint, AiSummaryItem, SubtitleCue } from '../../common/Types';
import { looksLikeAiSummaryJson, normalizeAiSummaryItem } from '../../core/api/AiSummaryParser';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { AiSubtitleChatView } from '../ai/AiChatSheet';
import {
  PlayerAiTabBoxLayout,
  resolvePlayerAiTabBoxLayout
} from './PlayerInfoBoxStylePolicy';
import { AI_SUB_TABS } from './PlayerModels';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';

interface ResolvedOutlinePoint {
  text: string;
  timestamp: number; // >= 0 表示该要点有独立可跳转时间戳
  subtitleSnippet: string; // 若匹配到对应字幕原文，用于核对/提示
}

interface EffectiveSummaryView {
  text: string;
  outline: AiOutlinePart[];
}

function findMatchingCueInWindow(
  cues: SubtitleCue[],
  pointText: string,
  winStartSec: number,
  winEndSec: number
): SubtitleCue | null {
  if (cues.length === 0 || pointText.trim().length < 4) {
    return null;
  }
  const cleanPt: string = pointText.replace(/[\s，。！？、：；“”"'（）()\[\]【】\-—·,.!?:;]/g, '');
  if (cleanPt.length < 4) {
    return null;
  }
  const grams: string[] = [];
  for (let i = 0; i <= cleanPt.length - 2 && grams.length < 24; i++) {
    grams.push(cleanPt.substring(i, i + 2));
  }
  let bestCue: SubtitleCue | null = null;
  let bestScore: number = 0;
  for (let i = 0; i < cues.length; i++) {
    const c: SubtitleCue = cues[i];
    if (c.fromSec < winStartSec - 3) {
      continue;
    }
    if (winEndSec > winStartSec && c.fromSec > winEndSec + 3) {
      break;
    }
    const line: string = c.content;
    if (line.length < 2) {
      continue;
    }
    let hits: number = 0;
    for (let g = 0; g < grams.length; g++) {
      if (line.indexOf(grams[g]) >= 0) {
        hits += 1;
      }
    }
    if (hits > bestScore) {
      bestScore = hits;
      bestCue = c;
    }
  }
  return bestScore >= 2 ? bestCue : null;
}

function findNearestCueAtSec(cues: SubtitleCue[], sec: number): string {
  if (cues.length === 0 || sec < 0) {
    return '';
  }
  let lo: number = 0;
  let hi: number = cues.length - 1;
  let bestIdx: number = -1;
  let bestDist: number = 999999;
  while (lo <= hi) {
    const mid: number = (lo + hi) >>> 1;
    const c: SubtitleCue = cues[mid];
    if (sec >= c.fromSec && sec <= c.toSec) {
      return c.content;
    }
    const d: number = Math.min(Math.abs(sec - c.fromSec), Math.abs(sec - c.toSec));
    if (d < bestDist) {
      bestDist = d;
      bestIdx = mid;
    }
    if (sec < c.fromSec) {
      hi = mid - 1;
    } else {
      lo = mid + 1;
    }
  }
  if (bestIdx >= 0 && bestDist <= 6) {
    return cues[bestIdx].content;
  }
  return '';
}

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
  @Prop aiDataRev: number = 0;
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
  @Prop aiTranscriptSource: string = '';
  @Prop hasOfficialSubtitleTracks: boolean = false;
  @Prop subtitleTrackCount: number = 0;
  @Prop asrAvailable: boolean = false;
  @Prop asrConfigured: boolean = false;
  @Prop asrEnabled: boolean = false;
  @Prop asrKeyMissing: boolean = false;
  @Prop subtitleAllowedForAi: boolean = true;
  @Prop asrLoading: boolean = false;
  @Prop asrStatusHint: string = '';

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  scroller: Scroller = new Scroller();
  onSelectSubMode: (id: string) => void = () => {};
  onLoadAiSummary: () => void = () => {};
  onUseCustomAiSummary: () => void = () => {};
  onSeekSecFromChat: (sec: number) => void = () => {};
  onSeekSecFromOutline: (sec: number) => void = () => {};
  onLoadSubtitlesForAi: () => void = () => {};
  onOpenAiSettings: () => void = () => {};
  onPrepareTranscript: () => Promise<SubtitleCue[]> = async () => [];
  onForceAsrTranscript: (forceRefresh: boolean) => Promise<SubtitleCue[]> = async () => [];
  shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource) => boolean = () => false;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private aiBox(): PlayerAiTabBoxLayout {
    return resolvePlayerAiTabBoxLayout(this.playerInfoBoxStyle, Tokens.pagePad);
  }

  private aiSectionBg(): ResourceColor {
    return this.aiBox().showCardChrome ? Mat.cardBg(this.hdsOn, this.pal) : Color.Transparent;
  }

  private aiSectionBorder(): BorderOptions {
    if (this.aiBox().showCardChrome) {
      return Mat.cardBorder(this.hdsOn, this.pal);
    }
    return { width: { bottom: 0.5 }, color: this.pal.lineSoft };
  }

  @State private subtitleTimelineExpanded: boolean = false;
  @State private subtitleVisibleLimit: number = 60;

  private cachedRawSummary: string = '';
  private cachedRawBvid: string = '';
  private cachedRawSource: string = '';
  private cachedRawOutlineRev: number = -1;
  private cachedRawOutlineLen: number = -1;
  private cachedResolvedView: EffectiveSummaryView = { text: '', outline: [] };

  private aiOutlineList(): AiOutlinePart[] {
    return this.aiDataRev >= 0 ? this.panelData.aiSummaryOutline : this.panelData.aiSummaryOutline;
  }

  private aiSubtitleList(): SubtitleCue[] {
    return this.aiDataRev >= 0 ? this.panelData.subtitleCues : this.panelData.subtitleCues;
  }

  private effectiveSummaryView(): EffectiveSummaryView {
    const outline: AiOutlinePart[] = this.aiOutlineList();
    if (this.cachedRawSummary === this.aiSummaryText &&
      this.cachedRawBvid === this.currentBvid &&
      this.cachedRawSource === this.aiSummarySource &&
      this.cachedRawOutlineRev === this.aiDataRev &&
      this.cachedRawOutlineLen === outline.length) {
      return this.cachedResolvedView;
    }
    this.cachedRawSummary = this.aiSummaryText;
    this.cachedRawBvid = this.currentBvid;
    this.cachedRawSource = this.aiSummarySource;
    this.cachedRawOutlineRev = this.aiDataRev;
    this.cachedRawOutlineLen = outline.length;
    if (looksLikeAiSummaryJson(this.aiSummaryText)) {
      const safeItem: AiSummaryItem = normalizeAiSummaryItem({
        bvid: this.currentBvid,
        title: this.videoTitle,
        cover: '',
        summary: this.aiSummaryText,
        outline: outline,
        updatedAt: 0,
        source: this.aiSummarySource === 'official' ? 'official' : 'custom'
      });
      this.cachedResolvedView = {
        text: safeItem.summary,
        outline: safeItem.outline
      };
      return this.cachedResolvedView;
    }
    this.cachedResolvedView = {
      text: this.aiSummaryText,
      outline: outline
    };
    return this.cachedResolvedView;
  }

  private resolvePointsForPart(part: AiOutlinePart, partIdx: number, allOutline: AiOutlinePart[]): ResolvedOutlinePoint[] {
    const cues: SubtitleCue[] = this.aiSubtitleList();
    const out: ResolvedOutlinePoint[] = [];
    const nextStart: number = (partIdx + 1 < allOutline.length)
      ? allOutline[partIdx + 1].timestamp
      : -1;
    if (part.pointItems !== undefined && part.pointItems.length > 0) {
      for (let i = 0; i < part.pointItems.length; i++) {
        const item: AiOutlinePoint = part.pointItems[i];
        let ts: number = (item.timestamp !== undefined && Number.isFinite(item.timestamp) && item.timestamp >= 0)
          ? Math.floor(item.timestamp)
          : -1;
        let text: string = item.content.trim();
        if (ts < 0) {
          const inlineTs: number = extractFirstTimestampSec(text);
          if (inlineTs >= 0) {
            ts = inlineTs;
            text = stripLeadingTimestamp(text);
          }
        }
        let snippet: string = '';
        if (ts >= 0) {
          snippet = findNearestCueAtSec(cues, ts);
        } else if (cues.length > 0) {
          const matched: SubtitleCue | null = findMatchingCueInWindow(cues, text, part.timestamp, nextStart);
          if (matched !== null) {
            ts = Math.max(0, Math.floor(matched.fromSec));
            snippet = matched.content;
          }
        }
        if (text !== '') {
          out.push({ text: text, timestamp: ts, subtitleSnippet: snippet });
        }
      }
      return out;
    }
    for (let i = 0; i < part.points.length; i++) {
      let text: string = part.points[i].trim();
      if (text === '') {
        continue;
      }
      let ts: number = extractFirstTimestampSec(text);
      if (ts >= 0) {
        text = stripLeadingTimestamp(text);
      }
      let snippet: string = '';
      if (ts >= 0) {
        snippet = findNearestCueAtSec(cues, ts);
      } else if (cues.length > 0) {
        const matched: SubtitleCue | null = findMatchingCueInWindow(cues, text, part.timestamp, nextStart);
        if (matched !== null) {
          ts = Math.max(0, Math.floor(matched.fromSec));
          snippet = matched.content;
        }
      }
      out.push({ text: text, timestamp: ts, subtitleSnippet: snippet });
    }
    return out;
  }

  private visibleSubtitleCues(): SubtitleCue[] {
    const cues: SubtitleCue[] = this.aiSubtitleList();
    if (cues.length <= this.subtitleVisibleLimit) {
      return cues;
    }
    return cues.slice(0, this.subtitleVisibleLimit);
  }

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
              .fontColor(this.pal.accent)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(this.aiBox().chipRadius)
              .backgroundColor(this.pal.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.onLoadAiSummary();
              })
          }
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: this.aiBox().continuous ? 7 : 4 })
        .border(this.aiBox().showBottomDivider
          ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
          : { width: 0, color: Color.Transparent })
      }

      if (this.aiSubMode === 'chat') {
        AiSubtitleChatView({
          bvid: this.currentBvid,
          title: this.videoTitle,
          desc: this.videoDesc,
          subtitleCues: this.aiSubtitleList(),
          transcriptSource: this.aiTranscriptSource,
          hasOfficialSubtitleTracks: this.hasOfficialSubtitleTracks,
          asrAvailable: this.asrAvailable,
          asrConfigured: this.asrConfigured,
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
          },
          onForceAsrTranscript: async (forceRefresh: boolean): Promise<SubtitleCue[]> => {
            return await this.onForceAsrTranscript(forceRefresh);
          }
        })
          .layoutWeight(1)
          .width('100%')
      } else {
        Scroll(this.scroller) {
          Column({ space: this.aiBox().sectionSpace }) {
            if (this.aiLoading) {
              Stack({ alignContent: Alignment.Center }) {
                AiFlowGlow({ radius: this.aiBox().cardRadius })
                Column({ space: 10 }) {
                  LoadingProgress().width(30).height(30).color(this.pal.accent)
                  Text(this.aiLoadingHint !== '' ? this.aiLoadingHint : '正在获取视频 AI 总结与章节要点...')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim)
                }
                .width('100%')
                .padding(this.isCompactHeight
                  ? { top: 16, bottom: 16, left: 16, right: 16 }
                  : { top: 56, bottom: 56, left: 20, right: 20 })
                .alignItems(HorizontalAlign.Center)
              }
              .width('100%')
              .borderRadius(this.aiBox().cardRadius)
              .backgroundColor(this.aiSectionBg())
              .border(this.aiSectionBorder())
              .clip(true)
            } else if (this.hasAiSummary) {
              Column({ space: 8 }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.wand_and_stars'))
                    .fontSize(17)
                    .fontColor([this.pal.accent])
                  Text('一句话核心结论')
                    .fontSize(Tokens.fsSub)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                  if (this.aiSummarySource === 'official' || this.aiSummarySource === 'custom') {
                    Text(this.aiSummarySource === 'official' ? 'B站官方' : '自定义模型')
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(this.aiBox().chipRadius)
                      .backgroundColor(this.pal.accentSoft)
                  }
                  Blank()
                  if (this.aiSummarySource === 'official' && this.hasCustomAiApi) {
                    Text('改用 API')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.dim)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(this.aiBox().chipRadius)
                      .backgroundColor(this.pal.surface2)
                      .onClick(() => {
                        Haptics.tap();
                        this.onUseCustomAiSummary();
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                MarkdownTextView({
                  content: this.effectiveSummaryView().text,
                  fontSize: Tokens.fsBody,
                  lineHeight: 22,
                  textColor: this.pal.fg,
                  enableTimestamps: true,
                  copyable: true,
                  onTimestampClick: (sec: number) => {
                    this.onSeekSecFromOutline(sec);
                  }
                })
                  .width('100%')
              }
              .width('100%')
              .padding({
                left: this.aiBox().sectionPadH,
                right: this.aiBox().sectionPadH,
                top: this.aiBox().sectionPadV,
                bottom: this.aiBox().sectionPadV
              })
              .borderRadius(this.aiBox().cardRadius)
              .backgroundColor(this.pal.accentTintCard)
              .border(this.aiBox().showCardChrome
                ? { width: 1, color: this.pal.accentTintBorder }
                : { width: { bottom: 0.5 }, color: this.pal.accentTintBorder })
              .alignItems(HorizontalAlign.Start)

              ForEach(this.effectiveSummaryView().outline, (part: AiOutlinePart, idx: number) => {
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Text(Format.duration(part.timestamp))
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.accent)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(this.aiBox().chipRadius)
                      .backgroundColor(this.pal.accentSoft)
                      .flexShrink(0)
                    Text(part.title)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tick();
                    this.onSeekSecFromOutline(part.timestamp);
                  })

                  ForEach(this.resolvePointsForPart(part, idx, this.effectiveSummaryView().outline), (pt: ResolvedOutlinePoint, pi: number) => {
                    Row({ space: 8 }) {
                      if (pt.timestamp >= 0) {
                        Text(Format.duration(pt.timestamp))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                          .borderRadius(this.aiBox().timeBadgeRadius)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ top: 1 })
                          .flexShrink(0)
                      } else {
                        Row()
                          .width(4.5)
                          .height(4.5)
                          .borderRadius(2.25)
                          .backgroundColor(this.pal.accent)
                          .margin({ top: 8, left: 3, right: 3 })
                          .flexShrink(0)
                      }
                      Column({ space: 3 }) {
                        MarkdownTextView({
                          content: pt.text,
                          fontSize: Tokens.fsFoot,
                          lineHeight: 20,
                          textColor: this.pal.dim,
                          enableTimestamps: true,
                          copyable: false,
                          onTimestampClick: (sec: number) => {
                            this.onSeekSecFromOutline(sec);
                          }
                        })
                          .width('100%')
                        if (pt.subtitleSnippet !== '' && pt.subtitleSnippet !== pt.text) {
                          Text('「' + pt.subtitleSnippet + '」')
                            .fontSize(11)
                            .fontColor(this.pal.dim2)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
                    .borderRadius(this.aiBox().timeBadgeRadius)
                    .alignItems(VerticalAlign.Top)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      Haptics.tick();
                      const seekSec: number = pt.timestamp >= 0 ? pt.timestamp : part.timestamp;
                      this.onSeekSecFromOutline(seekSec);
                    })
                  }, (pt: ResolvedOutlinePoint, pi: number) => idx + '_' + pi + '_' + pt.timestamp + '_' + pt.text.length)
                }
                .width('100%')
                .padding({
                  left: this.aiBox().sectionPadH,
                  right: this.aiBox().sectionPadH,
                  top: this.aiBox().sectionPadV,
                  bottom: this.aiBox().sectionPadV
                })
                .borderRadius(this.aiBox().cardRadius)
                .backgroundColor(this.aiSectionBg())
                .border(this.aiSectionBorder())
                .alignItems(HorizontalAlign.Start)
              }, (part: AiOutlinePart, idx: number) => part.title + '_' + idx + '_' + this.aiSubtitleList().length)
            } else if (!this.aiSummaryEnabled) {
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(16)
                      .fontColor([this.pal.dim2])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(this.pal.surface2)

                  Column({ space: 2 }) {
                    Text('AI 总结已关闭')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                    Text('可在设置中随时重新开启')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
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
                  .fontColor(this.pal.dim)
                  .lineHeight(20)
                  .width('100%')

                Row() {
                  Text('前往 AI 设置')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accentInk)
                    .padding({ left: 18, right: 18, top: 9, bottom: 9 })
                    .borderRadius(this.aiBox().chipRadius)
                    .backgroundColor(this.pal.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      this.onOpenAiSettings();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding({
                left: this.aiBox().sectionPadH,
                right: this.aiBox().sectionPadH,
                top: this.isCompactHeight ? 12 : this.aiBox().sectionPadV,
                bottom: this.isCompactHeight ? 12 : this.aiBox().sectionPadV
              })
              .borderRadius(this.aiBox().cardRadius)
              .backgroundColor(this.aiSectionBg())
              .border(this.aiSectionBorder())
              .alignItems(HorizontalAlign.Start)
            } else {
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(16)
                      .fontColor([this.pal.accent])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(this.pal.accentSoft)

                  Column({ space: 2 }) {
                    Text(this.aiError !== '' ? 'AI 总结未完成' : 'AI 视频总结')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                    Text(this.aiSourceSummaryLabel())
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.gearshape'))
                      .fontSize(15)
                      .fontColor([this.pal.dim])
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(this.pal.surface2)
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
                  .backgroundColor(this.pal.lineSoft)

                Text(this.aiError !== ''
                  ? this.aiError
                  : (this.hasCustomAiApi
                    ? '默认手动触发，进入本页不会自动调用模型或消耗 Token。确认需要后再点击下方按钮生成核心摘要与章节时间轴。'
                    : '默认手动触发，进入本页不会自动发起请求。点击下方按钮获取该视频的 AI 核心摘要与章节时间轴。'))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim)
                  .lineHeight(20)
                  .width('100%')

                Row({ space: 6 }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor((this.aiSubtitleList().length > 0 || this.asrAvailable || (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi))
                      ? this.pal.ok
                      : this.pal.dim2)
                  Text(this.aiSubtitleList().length > 0
                    ? (this.aiTranscriptSource === 'asr'
                      ? ('已就绪 ' + this.aiSubtitleList().length + ' 段语音转写文稿')
                      : ('已就绪 ' + this.aiSubtitleList().length + ' 条字幕'))
                    : (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi
                      ? '已检测到官方字幕，生成时自动读取'
                      : (this.asrAvailable
                        ? '已启用语音转写兜底，无官方字幕时自动转写'
                        : '生成时按需读取官方总结或字幕')))
                    .fontSize(Tokens.fsCaption)
                    .fontColor((this.aiSubtitleList().length > 0 || this.asrAvailable || (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi))
                      ? this.pal.ok
                      : this.pal.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.asrConfigured && !this.asrLoading) {
                    Text(this.aiTranscriptSource === 'asr' && this.aiSubtitleList().length > 0 ? '重新转写' : '改用语音转写')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(this.aiBox().chipRadius)
                      .backgroundColor(this.pal.accentSoft)
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        const force: boolean = this.aiTranscriptSource === 'asr' && this.aiSubtitleList().length > 0;
                        void this.onForceAsrTranscript(force);
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 10 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(14)
                      .fontColor([this.pal.accentInk])
                    Text(this.aiError !== '' ? '重新生成总结' : '生成总结')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accentInk)
                      .maxLines(1)
                  }
                  .padding({ left: 18, right: 18, top: 10, bottom: 10 })
                  .borderRadius(this.aiBox().chipRadius)
                  .backgroundColor(this.pal.accent)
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
                      .fontColor(this.pal.fg)
                      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                      .borderRadius(this.aiBox().chipRadius)
                      .backgroundColor(this.pal.surface2)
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
              .padding({
                left: this.aiBox().sectionPadH,
                right: this.aiBox().sectionPadH,
                top: this.isCompactHeight ? 12 : this.aiBox().sectionPadV,
                bottom: this.isCompactHeight ? 12 : this.aiBox().sectionPadV
              })
              .borderRadius(this.aiBox().cardRadius)
              .backgroundColor(this.aiSectionBg())
              .border(this.aiSectionBorder())
              .alignItems(HorizontalAlign.Start)
            }
            // 可折叠原文静音/CC 字幕时间节点列表（点击任意字幕行直接空降视频位置，便于核对原文）
            if (this.aiSubtitleList().length > 0 || this.subtitleTrackCount > 0) {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.list_bullet'))
                    .fontSize(15)
                    .fontColor([this.pal.accent])
                  Text('字幕时间节点')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                  Text(this.aiSubtitleList().length > 0
                    ? ('共 ' + this.aiSubtitleList().length + ' 条 · 点击跳转')
                    : ('发现 ' + this.subtitleTrackCount + ' 条字幕轨 · 点击加载'))
                    .fontSize(11)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  SymbolGlyph(this.subtitleTimelineExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                    .fontSize(13)
                    .fontColor([this.pal.dim2])
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  Haptics.tick();
                  if (this.aiSubtitleList().length === 0 && this.subtitleTrackCount > 0) {
                    this.subtitleTimelineExpanded = true;
                    this.onLoadSubtitlesForAi();
                  } else {
                    this.subtitleTimelineExpanded = !this.subtitleTimelineExpanded;
                  }
                })

                if (this.subtitleTimelineExpanded && this.aiSubtitleList().length > 0) {
                  Column({ space: 4 }) {
                    ForEach(this.visibleSubtitleCues(), (cue: SubtitleCue, cIdx: number) => {
                      Row({ space: 8 }) {
                        Text(Format.duration(Math.max(0, Math.floor(cue.fromSec))))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(this.aiBox().timeBadgeRadius)
                          .backgroundColor(this.pal.accentSoft)
                          .flexShrink(0)
                        Text(cue.content)
                          .fontSize(Tokens.fsFoot)
                          .fontColor(this.pal.dim)
                          .lineHeight(19)
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .padding({ left: 4, right: 4, top: 4, bottom: 4 })
                      .borderRadius(this.aiBox().timeBadgeRadius)
                      .alignItems(VerticalAlign.Top)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .onClick(() => {
                        Haptics.tick();
                        this.onSeekSecFromOutline(Math.max(0, Math.floor(cue.fromSec)));
                      })
                    }, (cue: SubtitleCue, cIdx: number) => 'subcue_' + cIdx + '_' + Math.floor(cue.fromSec))

                    if (this.aiSubtitleList().length > this.subtitleVisibleLimit) {
                      Row() {
                        Text('展开更多字幕（剩余 ' + (this.aiSubtitleList().length - this.subtitleVisibleLimit) + ' 条）')
                          .fontSize(11.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                          .borderRadius(this.aiBox().chipRadius)
                          .backgroundColor(this.pal.accentSoft)
                          .onClick(() => {
                            Haptics.tick();
                            this.subtitleVisibleLimit += 80;
                          })
                      }
                      .width('100%')
                      .justifyContent(FlexAlign.Center)
                      .padding({ top: 4 })
                    }
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({
                left: this.aiBox().sectionPadH,
                right: this.aiBox().sectionPadH,
                top: this.aiBox().sectionPadV,
                bottom: this.aiBox().sectionPadV
              })
              .borderRadius(this.aiBox().cardRadius)
              .backgroundColor(this.aiSectionBg())
              .border(this.aiSectionBorder())
              .alignItems(HorizontalAlign.Start)
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({
            left: this.aiBox().outerPadH,
            right: this.aiBox().outerPadH,
            top: this.isPanelImmersive ? this.contentTopPad : (this.aiBox().continuous ? 0 : 6)
          })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onWillScroll((_xOffset: number, yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): OffsetResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { xOffset: 0, yOffset: 0 };
          }
          if (this.shouldBlockScrollForStageDrag(yOffset, scrollSource)) {
            return { xOffset: 0, yOffset: 0 };
          }
          return undefined;
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
