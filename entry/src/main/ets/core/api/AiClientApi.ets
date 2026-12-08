import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { AiChatMessage, AiOutlinePart, AiSummaryItem, SubtitleCue } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { AppSettings } from '../storage/PrefsStore';

export interface AiProviderPreset {
  id: string;
  name: string;
  baseUrl: string;
  defaultModel: string;
  hint: string;
}

export const AI_PROVIDER_PRESETS: AiProviderPreset[] = [
  {
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com',
    defaultModel: 'deepseek-chat',
    hint: '兼容 OpenAI 接口，中文总结质量稳定'
  },
  {
    id: 'bailian',
    name: '阿里云百炼',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-flash',
    hint: 'qwen-flash 响应极快、性价比高'
  },
  {
    id: 'siliconflow',
    name: '硅基流动',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'Qwen/Qwen2.5-7B-Instruct',
    hint: '多模型聚合，免费额度友好'
  },
  {
    id: 'zhipu',
    name: '智谱 GLM',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    defaultModel: 'glm-4-flash',
    hint: 'glm-4-flash 极速低延迟推理'
  },
  {
    id: 'custom',
    name: '自定义兼容接口',
    baseUrl: '',
    defaultModel: '',
    hint: '任意兼容 OpenAI Chat Completions 协议的服务端'
  }
];

export const ASR_PROVIDER_PRESETS: AiProviderPreset[] = [
  {
    id: 'siliconflow',
    name: '硅基流动 SenseVoice',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'FunAudioLLM/SenseVoiceSmall',
    hint: '中文语音转写速度快、免费可用'
  },
  {
    id: 'openai',
    name: 'OpenAI Whisper',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'whisper-1',
    hint: '标准 OpenAI Audio Transcriptions 接口'
  },
  {
    id: 'bailian',
    name: '阿里云百炼 Paraformer',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'paraformer-realtime-v2',
    hint: '阿里云中文语音识别'
  },
  {
    id: 'custom',
    name: '自定义转写接口',
    baseUrl: '',
    defaultModel: '',
    hint: '兼容 /audio/transcriptions 的语音转写端点'
  }
];

export interface AiTestResult {
  ok: boolean;
  latencyMs: number;
  message: string;
}

export interface AiChatReplyResult {
  ok: boolean;
  content: string;
  reasoning: string;
  error: string;
}

interface ChatMessagePayload {
  role: string;
  content: string;
}

interface ChatCompletionRequest {
  model: string;
  messages: ChatMessagePayload[];
  temperature: number;
  max_tokens: number;
  stream?: boolean;
  reasoning_effort?: string;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null, fallback: string = ''): string {
  if (typeof v === 'string') {
    return v;
  }
  return fallback;
}

function normalizeEndpoint(base: string, suffix: string): string {
  const clean: string = base.trim().replace(/\/+$/, '');
  if (clean === '') {
    return '';
  }
  if (clean.endsWith(suffix)) {
    return clean;
  }
  if (clean.endsWith('/v1') || clean.endsWith('/v4') || clean.indexOf('/compatible-mode/v1') >= 0) {
    return clean + suffix;
  }
  return clean + '/v1' + suffix;
}

function formatSecLabel(sec: number): string {
  const s: number = Math.max(0, Math.floor(sec));
  const m: number = Math.floor(s / 60);
  const r: number = s % 60;
  return (m < 10 ? '0' : '') + m + ':' + (r < 10 ? '0' : '') + r;
}

/**
 * AI 总结与字幕/语音转写服务引擎：
 * 1) 优先抓取 B 站官方 CC/AI 字幕（/x/player/wbi/v2）；
 * 2) 调用用户配置的 OpenAI Chat Completions 兼容接口（DeepSeek / 阿里云百炼 / 硅基流动 / 智谱 GLM / 自定义）
 *    生成结构化核心结论与可点击跳转的章节时间轴；
 * 3) 支持连通性测试与语音转写模型兜底配置。
 */
export class AiClientApi {
  /** 拉取 B 站视频自带 CC / AI 字幕时间轴 */
  static async fetchBiliSubtitles(bvid: string, cid: number): Promise<SubtitleCue[]> {
    if (bvid === '' || cid <= 0) {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/player/wbi/v2',
      { 'bvid': bvid, 'cid': String(cid) }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const subWrap: Record<string, Object> | null = data !== null ? asObj(data['subtitle']) : null;
    const subs = subWrap !== null ? subWrap['subtitles'] : undefined;
    if (!Array.isArray(subs) || subs.length === 0) {
      return [];
    }
    let pickedUrl: string = '';
    for (let i = 0; i < subs.length; i++) {
      const item: Record<string, Object> | null = asObj(subs[i] as Object);
      if (item === null) {
        continue;
      }
      const lan: string = asStr(item['lan']);
      const u: string = asStr(item['subtitle_url']);
      if (u !== '') {
        if (pickedUrl === '' || lan.indexOf('zh') >= 0) {
          pickedUrl = u;
          if (lan.indexOf('zh') >= 0) {
            break;
          }
        }
      }
    }
    if (pickedUrl === '') {
      return [];
    }
    const fullUrl: string = pickedUrl.startsWith('//') ? ('https:' + pickedUrl) : pickedUrl;
    const subRes: HttpJsonResult = await BiliHttp.getJson(fullUrl);
    if (subRes.raw === null) {
      return [];
    }
    const body = subRes.raw['body'];
    if (!Array.isArray(body)) {
      return [];
    }
    const cues: SubtitleCue[] = [];
    for (let i = 0; i < body.length; i++) {
      const line: Record<string, Object> | null = asObj(body[i] as Object);
      if (line === null) {
        continue;
      }
      const content: string = asStr(line['content']).trim();
      if (content !== '') {
        cues.push({
          fromSec: Number(line['from'] ?? 0),
          toSec: Number(line['to'] ?? 0),
          content: content
        });
      }
    }
    return cues;
  }

  /** 将字幕数组压缩为带时间戳的精炼文稿（控制 Token 消耗与速度） */
  static formatSubtitlesPrompt(cues: SubtitleCue[], maxChars: number = 9000): string {
    const lines: string[] = [];
    let totalLen: number = 0;
    const step: number = cues.length > 260 ? Math.ceil(cues.length / 260) : 1;
    for (let i = 0; i < cues.length; i += step) {
      const line: string = '[' + formatSecLabel(cues[i].fromSec) + '] ' + cues[i].content;
      if (totalLen + line.length > maxChars) {
        break;
      }
      lines.push(line);
      totalLen += line.length + 1;
    }
    return lines.join('\n');
  }

  /** 调用用户配置的 OpenAI 兼容模型生成结构化总结 */
  static async generateCustomSummary(
    cfg: AppSettings,
    bvid: string,
    title: string,
    desc: string,
    cover: string,
    cues: SubtitleCue[]
  ): Promise<AiSummaryItem | null> {
    const endpoint: string = normalizeEndpoint(cfg.aiBaseUrl, '/chat/completions');
    const apiKey: string = cfg.aiApiKey.trim();
    const model: string = cfg.aiModel.trim();
    if (endpoint === '' || apiKey === '' || model === '') {
      return null;
    }

    const transcript: string = cues.length > 0
      ? AiClientApi.formatSubtitlesPrompt(cues)
      : ('（该视频暂无官方字幕，请根据标题与简介整理核心要点）\n简介：' + desc);

    const sysMsg: string =
      '你是高效的中文视频总结助手。请仅输出严格合法的 JSON（不要 Markdown 代码块包裹），结构为：' +
      '{"summary":"一句话总结(40~90字)","outline":[{"title":"章节标题","timestamp":秒数整数,"points":["要点1","要点2"]}]}。' +
      '章节数量控制在 3~6 个，timestamp 取字幕对应秒数整数。';
    const userMsg: string = '视频标题：' + title + '\n\n字幕与内容：\n' + transcript;

    const payload: ChatCompletionRequest = {
      model: model,
      messages: [
        { role: 'system', content: sysMsg },
        { role: 'user', content: userMsg }
      ],
      temperature: 0.3,
      max_tokens: 1400
    };

    try {
      const sess: rcp.Session = rcp.createSession({
        requestConfiguration: {
          transfer: { timeout: { connectMs: 10000, transferMs: 45000 } }
        }
      });
      const req: rcp.Request = new rcp.Request(
        endpoint,
        'POST',
        {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + apiKey
        },
        JSON.stringify(payload)
      );
      const resp: rcp.Response = await sess.fetch(req);
      const rawText: string = resp.toString() ?? '';
      sess.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300 || rawText === '') {
        return null;
      }
      const root = JSON.parse(rawText) as Record<string, Object>;
      const choices = root['choices'];
      if (!Array.isArray(choices) || choices.length === 0) {
        return null;
      }
      const first: Record<string, Object> | null = asObj(choices[0] as Object);
      const msg: Record<string, Object> | null = first !== null ? asObj(first['message']) : null;
      let content: string = msg !== null ? asStr(msg['content']).trim() : '';
      if (content === '') {
        return null;
      }
      // 去除模型可能附带的 ```json 包裹或 <think> 思考段
      content = content.replace(/<think>[\s\S]*?<\/think>/g, '').trim();
      if (content.startsWith('```')) {
        content = content.replace(/^```[a-zA-Z]*\s*/, '').replace(/\s*```$/, '').trim();
      }
      const parsed: AiSummaryItem | null = AiClientApi.parseAiJson(content, bvid, title, cover);
      if (parsed !== null) {
        return parsed;
      }
      // 兜底：若模型返回纯文本而非 JSON，也优雅展示出来
      return {
        bvid: bvid,
        title: title,
        cover: cover,
        summary: content.substring(0, 600),
        outline: [],
        updatedAt: Date.now(),
        source: 'custom'
      };
    } catch (_e) {
      return null;
    }
  }

  private static parseAiJson(raw: string, bvid: string, title: string, cover: string): AiSummaryItem | null {
    try {
      const startIdx: number = raw.indexOf('{');
      const endIdx: number = raw.lastIndexOf('}');
      if (startIdx < 0 || endIdx <= startIdx) {
        return null;
      }
      const obj = JSON.parse(raw.substring(startIdx, endIdx + 1)) as Record<string, Object>;
      const summary: string = asStr(obj['summary']).trim();
      const outline: AiOutlinePart[] = [];
      const rawOutline = obj['outline'];
      if (Array.isArray(rawOutline)) {
        for (let i = 0; i < rawOutline.length; i++) {
          const p: Record<string, Object> | null = asObj(rawOutline[i] as Object);
          if (p === null) {
            continue;
          }
          const pts: string[] = [];
          const rawPts = p['points'];
          if (Array.isArray(rawPts)) {
            for (let j = 0; j < rawPts.length; j++) {
              const s: string = String(rawPts[j] ?? '').trim();
              if (s !== '') {
                pts.push(s);
              }
            }
          }
          outline.push({
            title: asStr(p['title'], '要点 ' + (i + 1)),
            timestamp: Math.max(0, Math.floor(Number(p['timestamp'] ?? 0))),
            points: pts
          });
        }
      }
      if (summary === '' && outline.length === 0) {
        return null;
      }
      return {
        bvid: bvid,
        title: title,
        cover: cover,
        summary: summary !== '' ? summary : '已完成本视频 AI 章节提炼',
        outline: outline,
        updatedAt: Date.now(),
        source: 'custom'
      };
    } catch (_e) {
      return null;
    }
  }

  /** 测试用户配置的模型接口与 API Key 连通性 */
  static async testChatConnection(baseUrl: string, model: string, apiKey: string): Promise<AiTestResult> {
    const endpoint: string = normalizeEndpoint(baseUrl, '/chat/completions');
    if (endpoint === '' || model.trim() === '' || apiKey.trim() === '') {
      return { ok: false, latencyMs: 0, message: '请先填写完整的接口地址、模型名称与 API Key' };
    }
    const t0: number = Date.now();
    try {
      const sess: rcp.Session = rcp.createSession({
        requestConfiguration: {
          transfer: { timeout: { connectMs: 8000, transferMs: 15000 } }
        }
      });
      const body: ChatCompletionRequest = {
        model: model.trim(),
        messages: [{ role: 'user', content: '回复 OK' }],
        temperature: 0,
        max_tokens: 8
      };
      const req: rcp.Request = new rcp.Request(
        endpoint,
        'POST',
        {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + apiKey.trim()
        },
        JSON.stringify(body)
      );
      const resp: rcp.Response = await sess.fetch(req);
      const dt: number = Date.now() - t0;
      const txt: string = resp.toString() ?? '';
      sess.close();
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return { ok: true, latencyMs: dt, message: '连接成功（' + dt + ' ms）' };
      }
      return {
        ok: false,
        latencyMs: dt,
        message: 'HTTP ' + resp.statusCode + (txt.length > 0 ? '：' + txt.substring(0, 80) : '')
      };
    } catch (e) {
      return { ok: false, latencyMs: Date.now() - t0, message: '请求失败：' + String(e) };
    }
  }

  /**
   * PiliNara AI 字幕多轮流式对话引擎：
   * - 将视频标题、简介与带时间戳的 CC/AI 字幕注入 system 上下文（无字幕时自动提示并基于标题简介作答）；
   * - 通过 rcp HTTP SSE 流式实时回调正文与思考过程（兼容 DeepSeek R1 `reasoning_content` 与 `<think>` 标签）；
   * - 支持 reasoning_effort 思考深度调节，非流式接口自动兼容解析。
   */
  static async streamSubtitleChat(
    cfg: AppSettings,
    title: string,
    desc: string,
    cues: SubtitleCue[],
    history: AiChatMessage[],
    onDelta: (contentSoFar: string, reasoningSoFar: string) => void
  ): Promise<AiChatReplyResult> {
    const endpoint: string = normalizeEndpoint(cfg.aiBaseUrl, '/chat/completions');
    const apiKey: string = cfg.aiApiKey.trim();
    const model: string = cfg.aiModel.trim();
    if (endpoint === '' || apiKey === '' || model === '') {
      return {
        ok: false,
        content: '',
        reasoning: '',
        error: '请先在「设置 / AI 总结」中配置兼容 OpenAI 的模型地址、模型名与 API Key'
      };
    }

    const transcript: string = cues.length > 0
      ? AiClientApi.formatSubtitlesPrompt(cues, 12000)
      : '';
    const sysPrompt: string = transcript !== ''
      ? ('你是 B 站视频伴读助手。下面是用户正在观看的视频标题与带时间戳的字幕文稿，请紧扣视频内容回答问题，' +
        '引用具体画面或观点时请在句中标注 `[mm:ss]` 时间戳方便用户点击跳转。\n\n视频标题：' + title +
        (desc !== '' ? ('\n视频简介：' + desc.substring(0, 400)) : '') +
        '\n\n字幕文稿：\n' + transcript)
      : ('你是 B 站视频伴读助手。该视频暂无官方 CC/AI 字幕，请礼貌说明并基于视频标题与简介尽可能帮助用户。\n\n视频标题：' +
        title + (desc !== '' ? ('\n视频简介：' + desc.substring(0, 600)) : ''));

    const msgs: ChatMessagePayload[] = [{ role: 'system', content: sysPrompt }];
    const startIdx: number = Math.max(0, history.length - 12);
    for (let i = startIdx; i < history.length; i++) {
      const m: AiChatMessage = history[i];
      if (m.content.trim() !== '') {
        msgs.push({ role: m.role === 'assistant' ? 'assistant' : 'user', content: m.content });
      }
    }

    const payload: ChatCompletionRequest = {
      model: model,
      messages: msgs,
      temperature: 0.4,
      max_tokens: 1800,
      stream: true
    };
    if (cfg.aiThinkingEffort !== '' && cfg.aiThinkingEffort !== 'auto') {
      payload.reasoning_effort = cfg.aiThinkingEffort;
    }

    let contentAcc: string = '';
    let reasoningAcc: string = '';
    let sseBuf: string = '';
    let receivedSse: boolean = false;
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

    const extractThinkInline = (): void => {
      const openIdx: number = contentAcc.indexOf('<think>');
      if (openIdx >= 0) {
        const closeIdx: number = contentAcc.indexOf('</think>');
        if (closeIdx > openIdx) {
          const thinkPart: string = contentAcc.substring(openIdx + 7, closeIdx).trim();
          const before: string = contentAcc.substring(0, openIdx);
          const after: string = contentAcc.substring(closeIdx + 8);
          if (thinkPart !== '') {
            reasoningAcc = reasoningAcc !== '' ? (reasoningAcc + '\n' + thinkPart) : thinkPart;
          }
          contentAcc = (before + after).trimStart();
        }
      }
    };

    const consumeSseLines = (chunkText: string): void => {
      sseBuf += chunkText;
      let nl: number = sseBuf.indexOf('\n');
      while (nl >= 0) {
        const line: string = sseBuf.substring(0, nl).trim();
        sseBuf = sseBuf.substring(nl + 1);
        if (line.startsWith('data:')) {
          const dataStr: string = line.substring(5).trim();
          if (dataStr !== '' && dataStr !== '[DONE]') {
            receivedSse = true;
            try {
              const obj = JSON.parse(dataStr) as Record<string, Object>;
              const choices = obj['choices'];
              if (Array.isArray(choices) && choices.length > 0) {
                const c0: Record<string, Object> | null = asObj(choices[0] as Object);
                const delta: Record<string, Object> | null = c0 !== null ? asObj(c0['delta']) : null;
                if (delta !== null) {
                  const rPiece: string = asStr(delta['reasoning_content']);
                  const cPiece: string = asStr(delta['content']);
                  if (rPiece !== '') {
                    reasoningAcc += rPiece;
                  }
                  if (cPiece !== '') {
                    contentAcc += cPiece;
                    extractThinkInline();
                  }
                  if (rPiece !== '' || cPiece !== '') {
                    onDelta(contentAcc, reasoningAcc);
                  }
                }
              }
            } catch (_e) {
            }
          }
        }
        nl = sseBuf.indexOf('\n');
      }
    };

    let sess: rcp.Session | null = null;
    try {
      sess = rcp.createSession({
        requestConfiguration: {
          transfer: { timeout: { connectMs: 12000, transferMs: 65000 } },
          tracing: {
            httpEventsHandler: {
              onDataReceive: (incoming: ArrayBuffer): number => {
                if (incoming.byteLength > 0) {
                  const txt: string = decoder.decodeToString(new Uint8Array(incoming));
                  consumeSseLines(txt);
                }
                return incoming.byteLength;
              }
            }
          }
        }
      });
      const req: rcp.Request = new rcp.Request(
        endpoint,
        'POST',
        {
          'Content-Type': 'application/json',
          'Accept': 'text/event-stream, application/json',
          'Authorization': 'Bearer ' + apiKey
        },
        JSON.stringify(payload)
      );
      const resp: rcp.Response = await sess.fetch(req);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        const errBody: string = resp.toString() ?? '';
        return {
          ok: false,
          content: '',
          reasoning: '',
          error: 'HTTP ' + resp.statusCode + (errBody !== '' ? ('：' + errBody.substring(0, 100)) : '')
        };
      }
      if (!receivedSse) {
        const rawText: string = resp.toString() ?? '';
        if (rawText.indexOf('data:') >= 0) {
          consumeSseLines(rawText + '\n');
        } else if (rawText.trim() !== '') {
          try {
            const root = JSON.parse(rawText) as Record<string, Object>;
            const choices = root['choices'];
            if (Array.isArray(choices) && choices.length > 0) {
              const first: Record<string, Object> | null = asObj(choices[0] as Object);
              const msg: Record<string, Object> | null = first !== null ? asObj(first['message']) : null;
              if (msg !== null) {
                reasoningAcc = asStr(msg['reasoning_content']).trim();
                contentAcc = asStr(msg['content']).trim();
                extractThinkInline();
                onDelta(contentAcc, reasoningAcc);
              }
            }
          } catch (_e) {
          }
        }
      }
      if (contentAcc.trim() === '' && reasoningAcc.trim() === '') {
        return { ok: false, content: '', reasoning: '', error: '模型返回为空，请检查模型名称与额度' };
      }
      return { ok: true, content: contentAcc.trim(), reasoning: reasoningAcc.trim(), error: '' };
    } catch (e) {
      return { ok: false, content: contentAcc, reasoning: reasoningAcc, error: '请求异常：' + String(e) };
    } finally {
      if (sess !== null) {
        try {
          sess.close();
        } catch (_e) {
        }
      }
    }
  }
}
