import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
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
  onSeekSec: (sec: number) => void = () => {};
  onOpenSettings: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private messages: AiChatMessage[] = [];
  @State private draft: string = '';
  @State private streaming: boolean = false;
  @State private streamContent: string = '';
  @State private streamReasoning: string = '';
  @State private expandedReasonIds: string[] = [];
  @State private thinkingEffort: string = PrefsStore.settings().aiThinkingEffort;
  @State private presets: string[] = PrefsStore.settings().aiPromptPresets.slice();

  aboutToAppear(): void {
    this.loadForVideo();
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
    this.streaming = false;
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

  private async sendMessage(rawText: string): Promise<void> {
    const text: string = rawText.trim();
    if (text === '' || this.streaming) {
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
    this.messages = nextHist;
    this.draft = '';
    this.streaming = true;
    this.streamContent = '';
    this.streamReasoning = '';

    const res: AiChatReplyResult = await AiClientApi.streamSubtitleChat(
      cfg,
      this.title,
      this.desc,
      this.subtitleCues,
      nextHist,
      (cNow: string, rNow: string) => {
        this.streamContent = cNow;
        this.streamReasoning = rNow;
      }
    );

    this.streaming = false;
    if (res.ok) {
      const botMsg: AiChatMessage = {
        id: 'a_' + Date.now(),
        role: 'assistant',
        content: res.content !== '' ? res.content : '（模型仅输出了思考过程，未返回正文）',
        reasoning: res.reasoning !== '' ? res.reasoning : undefined,
        createdAt: Date.now()
      };
      this.messages = nextHist.concat([botMsg]);
      PrefsStore.saveAiChatHistory(this.bvid, this.messages);
      Haptics.success();
    } else {
      Toast.err(res.error !== '' ? res.error : 'AI 回复失败');
    }
    this.streamContent = '';
    this.streamReasoning = '';
  }

  build() {
    Column({ space: 10 }) {
      // 顶部状态条（字幕状态 + 思考强度 + 清空记录）
      Row({ space: 6 }) {
        Text(this.subtitleCues.length > 0
          ? ('已载入 ' + this.subtitleCues.length + ' 条字幕')
          : '无官方字幕（基于标题简介问答）')
          .fontSize(11)
          .fontColor(this.subtitleCues.length > 0 ? Tokens.accent : Tokens.dim2)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.subtitleCues.length > 0 ? Tokens.accentSoft : Tokens.surface2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(effortLabel(this.thinkingEffort))
          .fontSize(11)
          .fontColor(Tokens.dim)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => { this.cycleThinkingEffort(); })

        if (this.messages.length > 0) {
          Text('清空')
            .fontSize(11)
            .fontColor(Tokens.err)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => { this.clearHistory(); })
        }
      }
      .width('100%')

      // Prompt 预设快捷问法
      if (this.messages.length === 0 && !this.streaming) {
        Column({ space: 6 }) {
          Text('试试直接提问')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .width('100%')
          ForEach(this.presets, (pr: string, idx: number) => {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.wand_and_stars'))
                .fontSize(13)
                .fontColor([Tokens.accent])
              Text(pr)
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => { void this.sendMessage(pr); })
          }, (pr: string, idx: number) => 'pr_' + idx)
        }
        .width('100%')
      }

      // 历史对话气泡列表
      ForEach(this.messages, (m: AiChatMessage) => {
        Column({ space: 6 }) {
          Row() {
            Text(m.role === 'user' ? '你' : 'AI 伴读助手')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(m.role === 'user' ? Tokens.accent : Tokens.dim2)
            Blank()
            Text('复制')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
              .onClick(() => {
                if (Format.copyText(m.content)) {
                  Haptics.soft();
                  Toast.ok('已复制内容');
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
                  .fontColor(Tokens.accent)
                Text('（' + m.reasoning.length + ' 字）')
                  .fontSize(10.5)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .onClick(() => { this.toggleReasoning(m.id); })

              if (this.isReasoningExpanded(m.id)) {
                Text(m.reasoning)
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
                  .lineHeight(18)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(9)
            .borderRadius(Tokens.rSm)
            .backgroundColor(Tokens.surface2)
          }

          Text(m.content)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .lineHeight(21)
            .width('100%')
            .copyOption(CopyOptions.LocalDevice)

          // 回复中提取的可点击 [mm:ss] 时间戳空降胶囊
          if (m.role === 'assistant' && extractAllTimestamps(m.content).length > 0) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(extractAllTimestamps(m.content), (chip: TimeJumpChip) => {
                Text('空降 ' + chip.label)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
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
        .backgroundColor(m.role === 'user' ? Tokens.accentTintCard : Mat.cardBg(this.hdsOn))
        .border(m.role === 'user' ? { width: 1, color: Tokens.accentTintBorder } : Mat.cardBorder(this.hdsOn))
        .alignItems(HorizontalAlign.Start)
      }, (m: AiChatMessage) => m.id)

      // 实时流式输出中的气泡
      if (this.streaming) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            LoadingProgress().width(14).height(14).color(Tokens.accent)
            Text(this.streamContent === '' && this.streamReasoning !== '' ? 'AI 正在深度思考...' : 'AI 正在回复...')
              .fontSize(11)
              .fontColor(Tokens.accent)
          }
          if (this.streamReasoning !== '') {
            Text(this.streamReasoning)
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .maxLines(5)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .padding(8)
              .borderRadius(Tokens.rSm)
              .backgroundColor(Tokens.surface2)
          }
          if (this.streamContent !== '') {
            Text(this.streamContent)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .lineHeight(21)
              .width('100%')
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))
        .alignItems(HorizontalAlign.Start)
      }

      // 底部多轮对话输入栏
      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: '针对本视频内容向 AI 提问...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => { this.draft = v; })
          .onSubmit(() => { void this.sendMessage(this.draft); })

        Text(this.streaming ? '...' : '发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.streaming ? Tokens.dim2 : Tokens.accent)
          .onClick(() => { void this.sendMessage(this.draft); })
      }
      .width('100%')
      .padding({ top: 4 })
    }
    .width('100%')
  }
}
