import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { resolveChatContentHeight, shouldPinChatAfterResize } from '../../common/ChatKeyboardResizeRules';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { MarkdownTextView } from '../../common/MarkdownText';
import { shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AiChatMessage, SubtitleCue } from '../../common/Types';
import { AiClientApi, AiChatReplyResult } from '../../core/api/AiClientApi';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

interface TimeJumpChip {
  label: string;
  sec: number;
}

function extractAllTimestamps(text: string): TimeJumpChip[] {
  const out: TimeJumpChip[] = [];
  const seen: Set<number> = new Set<number>();
  const re: RegExp = /(?:\[|【)?(?:(\d{1,2})[:：])?(\d{1,2})[:：](\d{2})(?:\]|】)?/g;
  let m: RegExpExecArray | null = re.exec(text);
  while (m !== null && out.length < 8) {
    const h: number = m[1] !== undefined && m[1] !== '' ? Number(m[1]) : 0;
    const min: number = Number(m[2]);
    const sec: number = Number(m[3]);
    if (Number.isFinite(h) && Number.isFinite(min) && Number.isFinite(sec) && sec < 60 && min < 60) {
      const total: number = h * 3600 + min * 60 + sec;
      if (!seen.has(total)) {
        seen.add(total);
        out.push({ label: Format.duration(total), sec: total });
      }
    }
    m = re.exec(text);
  }
  return out;
}

const THINK_EFFORTS: string[] = ['auto', 'low', 'medium', 'high'];

function effortLabel(id: string): string {
  if (id === 'low') {
    return '低思考';
  }
  if (id === 'medium') {
    return '中思考';
  }
  if (id === 'high') {
    return '深度思考';
  }
  return '自动思考';
}

/**
 * PiliNara 风格 AI 字幕多轮对话面板：
 * - 流式输出回答 + 可折叠思考过程（兼容 DeepSeek R1 reasoning_content 与 <think>）
 * - 支持思考深度切换、Prompt 快捷预设、回复内 [mm:ss] 时间戳一键跳转播放进度
 * - 按视频 BV 号本地持久化对话历史，无字幕视频提供友好提示与标题/简介兜底问答
 */
@Component
export struct AiSubtitleChatView {
  @Prop @Watch('onVideoChanged') bvid: string = '';
  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop subtitleCues: SubtitleCue[] = [];
  @Prop transcriptSource: string = '';
  @Prop hasOfficialSubtitleTracks: boolean = false;
  @Prop asrAvailable: boolean = false;
  @Prop asrConfigured: boolean = false;
  @Prop asrEnabled: boolean = false;
  @Prop asrKeyMissing: boolean = false;
  @Prop subtitleAllowedForAi: boolean = true;
  @Prop asrLoading: boolean = false;
  @Prop asrStatusHint: string = '';
  @Prop bottomInset: number = 0;
  @Prop contentTopPad: number = 0;
  @Prop isPanelImmersive: boolean = false;
  onSeekSec: (sec: number) => void = () => {};
  onOpenSettings: () => void = () => {};
  onPrepareTranscript: () => Promise<SubtitleCue[]> = async () => [];
  onForceAsrTranscript: (forceRefresh: boolean) => Promise<SubtitleCue[]> = async () => [];

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  @State private messages: AiChatMessage[] = [];
  @State private draft: string = '';
  @State private streaming: boolean = false;
  @State private preparingTranscript: boolean = false;
  @State private streamContent: string = '';
  @State private streamReasoning: string = '';
  @State private streamStatusHint: string = '';
  @State private expandedReasonIds: string[] = [];
  @State private thinkingEffort: string = PrefsStore.settings().aiThinkingEffort;
  @State private presets: string[] = PrefsStore.settings().aiPromptPresets.slice();

  private chatScroller: Scroller = new Scroller();
  private autoFollowBottom: boolean = true;
  private scrollTimer: number = -1;
  private chatViewportH: number = 0;
  private chatInputBarH: number = 0;
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('ai_chat_input');

  aboutToAppear(): void {
    this.loadForVideo();
  }

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
  }

  private onVideoChanged(): void {
    this.loadForVideo();
  }

  private loadForVideo(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.thinkingEffort = cfg.aiThinkingEffort;
    this.presets = cfg.aiPromptPresets.slice();
    this.messages = PrefsStore.loadAiChatHistory(this.bvid);
    this.streamContent = '';
    this.streamReasoning = '';
    this.streamStatusHint = '';
    this.streaming = false;
    this.preparingTranscript = false;
    this.autoFollowBottom = true;
  }

  private scheduleScrollToBottom(force: boolean = false, delayMs: number = 36): void {
    if (!force && !this.autoFollowBottom) {
      return;
    }
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
    }
    const safeDelay: number = Number.isFinite(delayMs) && delayMs >= 0 ? Math.floor(delayMs) : 36;
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      try {
        this.chatScroller.scrollEdge(Edge.Bottom);
      } catch (_e) {
      }
    }, safeDelay);
  }

  private updateChatViewportHeight(h: number): void {
    if (!Number.isFinite(h) || h <= 100 || Math.abs(h - this.chatViewportH) < 1) {
      return;
    }
    const prevContentH: number = resolveChatContentHeight(this.chatViewportH, this.chatInputBarH);
    this.chatViewportH = h;
    const nextContentH: number = resolveChatContentHeight(this.chatViewportH, this.chatInputBarH);
    if (shouldPinChatAfterResize(prevContentH, nextContentH)) {
      this.scheduleScrollToBottom(true, 90);
    }
  }

  private updateChatInputBarHeight(h: number): void {
    if (!Number.isFinite(h) || h < 32 || Math.abs(h - this.chatInputBarH) < 1) {
      return;
    }
    const prevContentH: number = resolveChatContentHeight(this.chatViewportH, this.chatInputBarH);
    this.chatInputBarH = h;
    const nextContentH: number = resolveChatContentHeight(this.chatViewportH, this.chatInputBarH);
    if (shouldPinChatAfterResize(prevContentH, nextContentH)) {
      this.scheduleScrollToBottom(true, 90);
    }
  }

  private transcriptStatusLabel(): string {
    if (this.subtitleCues.length > 0) {
      if (this.transcriptSource === 'asr') {
        return '已载入语音转写（' + this.subtitleCues.length + ' 段）';
      }
      return '已载入 ' + this.subtitleCues.length + ' 条字幕';
    }
    if (this.asrLoading || this.preparingTranscript) {
      return this.asrStatusHint !== '' ? this.asrStatusHint : '正在获取字幕 / 语音转写...';
    }
    if (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi) {
      return '已检测到官方字幕（提问时自动读取）';
    }
    if (this.asrAvailable) {
      return '无官方字幕 · 提问时自动语音转写';
    }
    if (this.asrEnabled && this.subtitleAllowedForAi && this.asrKeyMissing) {
      return '已开语音转写 · 请补全转写 API Key';
    }
    if (this.asrEnabled && !this.subtitleAllowedForAi) {
      return '画面字幕已关（设置可开未开字幕转写）';
    }
    return '无官方字幕（基于标题简介问答）';
  }

  private isStatusHighlighted(): boolean {
    return this.subtitleCues.length > 0 ||
      this.asrLoading ||
      this.preparingTranscript ||
      this.asrAvailable ||
      (this.hasOfficialSubtitleTracks && this.subtitleAllowedForAi);
  }

  private async triggerManualAsr(forceRefresh: boolean): Promise<void> {
    if (this.streaming || this.preparingTranscript || this.asrLoading) {
      return;
    }
    Haptics.tap();
    this.preparingTranscript = true;
    const cues: SubtitleCue[] = await this.onForceAsrTranscript(forceRefresh);
    this.preparingTranscript = false;
    if (cues.length > 0) {
      Haptics.success();
    }
  }

  private isReasoningExpanded(id: string): boolean {
    return this.expandedReasonIds.indexOf(id) >= 0;
  }

  private toggleReasoning(id: string): void {
    Haptics.tick();
    const idx: number = this.expandedReasonIds.indexOf(id);
    const next: string[] = this.expandedReasonIds.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(id);
    }
    this.expandedReasonIds = next;
  }

  private cycleThinkingEffort(): void {
    const idx: number = THINK_EFFORTS.indexOf(this.thinkingEffort);
    const next: string = THINK_EFFORTS[(idx + 1) % THINK_EFFORTS.length];
    this.thinkingEffort = next;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.aiThinkingEffort = next;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
    Toast.info('思考强度：' + effortLabel(next));
  }

  private clearHistory(): void {
    Haptics.soft();
    this.messages = [];
    PrefsStore.clearAiChatHistory(this.bvid);
    Toast.ok('已清空本视频 AI 对话记录');
  }

  private async runChatWithHistory(baseHist: AiChatMessage[]): Promise<void> {
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.aiApiKey.trim() === '' || cfg.aiBaseUrl.trim() === '' || cfg.aiModel.trim() === '') {
      Toast.info('请先在「设置 / AI 总结」填入 API Key 与模型');
      this.onOpenSettings();
      return;
    }

    const reqBvid: string = this.bvid;
    this.messages = baseHist;
    this.streaming = true;
    this.streamContent = '';
    this.streamReasoning = '';
    this.streamStatusHint = '';
    this.autoFollowBottom = true;
    this.scheduleScrollToBottom(true);

    let cuesForChat: SubtitleCue[] = this.subtitleCues;
    if (cuesForChat.length === 0 && this.subtitleAllowedForAi && (this.hasOfficialSubtitleTracks || this.asrAvailable)) {
      this.preparingTranscript = true;
      const prepared: SubtitleCue[] = await this.onPrepareTranscript();
      if (this.bvid !== reqBvid) {
        return;
      }
      this.preparingTranscript = false;
      if (prepared.length > 0) {
        cuesForChat = prepared;
      }
    }

    const resolvedSource: string = this.transcriptSource !== ''
      ? this.transcriptSource
      : (!this.hasOfficialSubtitleTracks && this.asrAvailable ? 'asr' : 'official');

    const res: AiChatReplyResult = await AiClientApi.streamSubtitleChat(
      cfg,
      this.title,
      this.desc,
      cuesForChat,
      baseHist,
      (cNow: string, rNow: string) => {
        if (this.bvid !== reqBvid) {
          return;
        }
        this.streamContent = cNow;
        this.streamReasoning = rNow;
        this.scheduleScrollToBottom(false);
      },
      resolvedSource,
      (hint: string) => {
        if (this.bvid !== reqBvid) {
          return;
        }
        this.streamStatusHint = hint;
        this.scheduleScrollToBottom(false);
      }
    );

    if (this.bvid !== reqBvid) {
      return;
    }
    this.streaming = false;
    this.streamStatusHint = '';
    if (res.ok) {
      const hasBody: boolean = res.content.trim() !== '';
      const botId: string = 'a_' + Date.now();
      const fallbackMsg: string = res.truncated === true
        ? '模型思考过程较长，已达本次输出上限，未能生成最终正文。已自动展开思考过程供参考，可点击下方「重新生成」或切换思考强度（如低思考 / 深度思考）后重试。'
        : '模型仅返回了思考过程，未能生成最终正文。已自动展开思考过程供参考，可点击下方「重新生成」或切换思考强度后重试。';
      const botMsg: AiChatMessage = {
        id: botId,
        role: 'assistant',
        content: hasBody ? res.content : fallbackMsg,
        reasoning: res.reasoning !== '' ? res.reasoning : undefined,
        reasoningFallback: hasBody ? undefined : true,
        extractedFromReasoning: res.extractedFromReasoning === true ? true : undefined,
        createdAt: Date.now()
      };
      this.messages = baseHist.concat([botMsg]);
      if (!hasBody && res.reasoning !== '' && this.expandedReasonIds.indexOf(botId) < 0) {
        this.expandedReasonIds = this.expandedReasonIds.concat([botId]);
      }
      PrefsStore.saveAiChatHistory(this.bvid, this.messages);
      if (hasBody) {
        Haptics.success();
      } else {
        Haptics.warn();
      }
      this.scheduleScrollToBottom(false);
    } else {
      Toast.err(res.error !== '' ? res.error : 'AI 回复失败');
    }
    this.streamContent = '';
    this.streamReasoning = '';
  }

  private async sendMessage(rawText: string): Promise<void> {
    const text: string = rawText.trim();
    if (text === '' || this.streaming || this.preparingTranscript) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.aiApiKey.trim() === '' || cfg.aiBaseUrl.trim() === '' || cfg.aiModel.trim() === '') {
      Toast.info('请先在「设置 / AI 总结」填入 API Key 与模型');
      this.onOpenSettings();
      return;
    }

    Haptics.confirm();
    const userMsg: AiChatMessage = {
      id: 'u_' + Date.now(),
      role: 'user',
      content: text,
      createdAt: Date.now()
    };
    const nextHist: AiChatMessage[] = this.messages.concat([userMsg]);
    this.draft = '';
    await this.runChatWithHistory(nextHist);
  }

  private async retryAssistantMessage(msgId: string): Promise<void> {
    if (this.streaming || this.preparingTranscript) {
      return;
    }
    let idx: number = -1;
    for (let i = 0; i < this.messages.length; i++) {
      if (this.messages[i].id === msgId) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      return;
    }
    let userIdx: number = -1;
    for (let i = idx - 1; i >= 0; i--) {
      if (this.messages[i].role === 'user') {
        userIdx = i;
        break;
      }
    }
    if (userIdx < 0) {
      return;
    }
    Haptics.confirm();
    const trimmed: AiChatMessage[] = this.messages.slice(0, userIdx + 1);
    await this.runChatWithHistory(trimmed);
  }

  private isFallbackMessage(m: AiChatMessage): boolean {
    return m.reasoningFallback === true || m.content.trim() === '（模型仅输出了思考过程，未返回正文）';
  }

  build() {
    Column() {
      // 可独立上下滚动的对话区（修复长回答无法下滑查看并被底部截断的问题）
      Scroll(this.chatScroller) {
        Column({ space: 10 }) {
          // 顶部状态条（字幕 / 语音转写状态 + 手动转写 + 思考强度 + 清空记录）
          Row({ space: 6 }) {
            Text(this.transcriptStatusLabel())
              .fontSize(11)
              .fontColor(this.isStatusHighlighted() ? this.pal.accent : this.pal.dim2)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.isStatusHighlighted() ? this.pal.accentSoft : this.pal.surface2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .onClick(() => {
                if (this.subtitleCues.length === 0 && this.asrEnabled && (this.asrKeyMissing || !this.subtitleAllowedForAi)) {
                  Haptics.tap();
                  this.onOpenSettings();
                }
              })

            if (!this.asrLoading && !this.preparingTranscript && (this.asrConfigured || this.asrAvailable)) {
              Text(this.transcriptSource === 'asr' && this.subtitleCues.length > 0
                ? '重新转写'
                : (this.subtitleCues.length > 0 || this.hasOfficialSubtitleTracks ? '改用语音转写' : '语音转写'))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .onClick(() => {
                  const force: boolean = this.transcriptSource === 'asr' && this.subtitleCues.length > 0;
                  void this.triggerManualAsr(force);
                })
            }

            Text(effortLabel(this.thinkingEffort))
              .fontSize(11)
              .fontColor(this.pal.dim)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .onClick(() => { this.cycleThinkingEffort(); })

            if (this.messages.length > 0) {
              Text('清空')
                .fontSize(11)
                .fontColor(this.pal.err)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .onClick(() => { this.clearHistory(); })
            }
          }
          .width('100%')

          // Prompt 预设快捷问法
          if (this.messages.length === 0 && !this.streaming) {
            Column({ space: 6 }) {
              Text('试试直接提问')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .width('100%')
              ForEach(this.presets, (pr: string, idx: number) => {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.wand_and_stars'))
                    .fontSize(13)
                    .fontColor([this.pal.accent])
                  Text(pr)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                .border(Mat.cardBorder(this.hdsOn, this.pal))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => { void this.sendMessage(pr); })
              }, (pr: string, idx: number) => 'pr_' + idx)
            }
            .width('100%')
          }

          // 历史对话气泡列表（AI 回复采用原生 Markdown 渲染，杜绝原始 ** / - 语法残留）
          ForEach(this.messages, (m: AiChatMessage) => {
            Column({ space: 6 }) {
              Row() {
                Text(m.role === 'user' ? '你' : 'AI 伴读助手')
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(m.role === 'user' ? this.pal.accent : this.pal.dim2)
                if (m.extractedFromReasoning === true) {
                  Text('思考过程提取')
                    .fontSize(10)
                    .fontColor(this.pal.accent)
                    .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accentSoft)
                    .margin({ left: 6 })
                }
                Blank()
                Text(this.isFallbackMessage(m) && m.reasoning !== undefined && m.reasoning !== '' ? '复制思考' : '复制')
                  .fontSize(10.5)
                  .fontColor(this.pal.dim2)
                  .onClick(() => {
                    const copySrc: string = (this.isFallbackMessage(m) && m.reasoning !== undefined && m.reasoning !== '')
                      ? m.reasoning
                      : m.content;
                    if (Format.copyText(copySrc)) {
                      Haptics.soft();
                      Toast.ok(this.isFallbackMessage(m) ? '已复制思考过程' : '已复制内容');
                    }
                  })
              }
              .width('100%')

              // 可折叠思考过程块（PiliNara Reasoning Block）
              if (m.reasoning !== undefined && m.reasoning !== '') {
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.isReasoningExpanded(m.id) ? '收起思考过程' : '查看思考过程')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                    Text('（' + m.reasoning.length + ' 字）')
                      .fontSize(10.5)
                      .fontColor(this.pal.dim2)
                  }
                  .width('100%')
                  .onClick(() => { this.toggleReasoning(m.id); })

                  if (this.isReasoningExpanded(m.id)) {
                    MarkdownTextView({
                      content: m.reasoning,
                      fontSize: 12,
                      lineHeight: 18,
                      textColor: this.pal.dim2,
                      enableTimestamps: false,
                      copyable: true
                    })
                      .width('100%')
                  }
                }
                .width('100%')
                .padding(9)
                .borderRadius(Tokens.rSm)
                .backgroundColor(this.pal.surface2)
              }

              if (m.role === 'assistant' && !this.isFallbackMessage(m)) {
                MarkdownTextView({
                  content: m.content,
                  fontSize: Tokens.fsBody,
                  lineHeight: 22,
                  textColor: this.pal.fg,
                  enableTimestamps: true,
                  copyable: true,
                  onTimestampClick: (sec: number) => {
                    this.onSeekSec(sec);
                  }
                })
                  .width('100%')
              } else {
                Text(m.content)
                  .fontSize(this.isFallbackMessage(m) ? Tokens.fsFoot : Tokens.fsBody)
                  .fontColor(this.isFallbackMessage(m) ? this.pal.dim : this.pal.fg)
                  .lineHeight(this.isFallbackMessage(m) ? 19 : 21)
                  .width('100%')
                  .copyOption(CopyOptions.LocalDevice)
              }

              if (m.role === 'assistant' && this.isFallbackMessage(m)) {
                Row({ space: 8 }) {
                  Text('重新生成')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accentInk)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => { void this.retryAssistantMessage(m.id); })

                  Text('切换思考强度（' + effortLabel(this.thinkingEffort) + '）')
                    .fontSize(11.5)
                    .fontColor(this.pal.fg)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => { this.cycleThinkingEffort(); })
                }
                .width('100%')
                .padding({ top: 2 })
              }

              // 回复中提取的可点击 [mm:ss] 时间戳空降胶囊
              if (m.role === 'assistant' && !this.isFallbackMessage(m) && extractAllTimestamps(m.content).length > 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(extractAllTimestamps(m.content), (chip: TimeJumpChip) => {
                    Text('空降 ' + chip.label)
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                      .margin({ right: 6, top: 4 })
                      .onClick(() => {
                        Haptics.tick();
                        this.onSeekSec(chip.sec);
                        Toast.info('已跳转至 ' + chip.label);
                      })
                  }, (chip: TimeJumpChip) => m.id + '_ts_' + chip.sec)
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(Tokens.rCard)
            .backgroundColor(m.role === 'user' ? this.pal.accentTintCard : Mat.cardBg(this.hdsOn, this.pal))
            .border(m.role === 'user' ? { width: 1, color: this.pal.accentTintBorder } : Mat.cardBorder(this.hdsOn, this.pal))
            .alignItems(HorizontalAlign.Start)
          }, (m: AiChatMessage) => m.id)

          // 实时流式输出 / 语音转写中的气泡（流式实时 Markdown 渲染）
          if (this.streaming || this.preparingTranscript) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                LoadingProgress().width(14).height(14).color(this.pal.accent)
                Text(this.preparingTranscript
                  ? (this.asrStatusHint !== '' ? this.asrStatusHint : '正在获取视频字幕 / 语音转写...')
                  : (this.streamStatusHint !== ''
                    ? this.streamStatusHint
                    : (this.streamContent === '' && this.streamReasoning !== '' ? 'AI 正在深度思考...' : 'AI 正在回复...')))
                  .fontSize(11)
                  .fontColor(this.pal.accent)
                  .layoutWeight(1)
                  .maxLines(2)
              }
              .width('100%')
              if (this.streamReasoning !== '') {
                Text(this.streamReasoning)
                  .fontSize(11.5)
                  .fontColor(this.pal.dim2)
                  .lineHeight(17)
                  .maxLines(5)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .padding(8)
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(this.pal.surface2)
              }
              if (this.streamContent !== '') {
                MarkdownTextView({
                  content: this.streamContent,
                  fontSize: Tokens.fsBody,
                  lineHeight: 22,
                  textColor: this.pal.fg,
                  enableTimestamps: true,
                  copyable: false,
                  onTimestampClick: (sec: number) => {
                    this.onSeekSec(sec);
                  }
                })
                  .width('100%')
              }
            }
            .width('100%')
            .padding(12)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .alignItems(HorizontalAlign.Start)
          }

          Blank().height(8)
        }
        .width('100%')
        .padding({
          left: Tokens.pagePad,
          right: Tokens.pagePad,
          top: this.isPanelImmersive ? this.contentTopPad : 6,
          bottom: 8
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .onWillScroll((_xOffset: number, yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource) => {
        if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
          return;
        }
        if (scrollSource === ScrollSource.DRAG && yOffset < -2) {
          this.autoFollowBottom = false;
        }
      })
      .onScrollEdge((side: Edge) => {
        if (side === Edge.Bottom) {
          this.autoFollowBottom = true;
        }
      })

      // 固定底部多轮对话输入栏（始终可见，不随长回答被顶出屏幕）
      Column() {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor(this.pal.lineSoft)
        Row({ space: 8 }) {
          TextInput({ text: this.draft, placeholder: '针对本视频内容向 AI 提问...' })
            .layoutWeight(1)
            .height(40)
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(this.pal.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => { this.draft = v; })
            .onFocus(() => {
              KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
              this.scheduleScrollToBottom(true, 160);
            })
            .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
            .onSubmit(() => { void this.sendMessage(this.draft); })

          Text(this.streaming || this.preparingTranscript ? '...' : '发送')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.streaming || this.preparingTranscript ? this.pal.dim2 : this.pal.accent)
            .onClick(() => { void this.sendMessage(this.draft); })
        }
        .width('100%')
        .padding({
          left: Tokens.pagePad,
          right: Tokens.pagePad,
          top: 8,
          bottom: Math.max(10, this.bottomInset + 6)
        })
      }
      .width('100%')
      .backgroundColor(this.pal.bg)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.updateChatInputBarHeight(Number(newArea.height));
      })
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      this.updateChatViewportHeight(Number(newArea.height));
    })
  }
}
