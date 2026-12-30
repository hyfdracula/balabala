import { fileIo } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import vrRender, { AudioTranscodeResult } from 'libvr_render.so';
import { AppCtx } from '../../common/AppCtx';
import { parseBiliSubtitleTrackMeta } from '../../common/SubtitleTrackRules';
import { AiChatMessage, AiSummaryItem, SubtitleCue, SubtitleTrackMeta } from '../../common/Types';
import { BILI_API_BASE, BILI_REFERER, BILI_WEB_UA, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { AppSettings } from '../storage/PrefsStore';
import { looksLikeAiSummaryJson, parseAiSummaryPayload } from './AiSummaryParser';
import {
  ASR_FALLBACK_413_LIMIT_BYTES,
  ASR_TARGET_BITRATE_BPS,
  AsrAudioSourceCandidate,
  AsrCompressionDecision,
  AsrDownloadTimeout,
  AsrUploadTimeout,
  computeAsrDownloadTimeoutMs,
  computeAsrUploadTimeoutMs,
  computeEffectiveAsrDurationSec,
  decideAsrAudioCompression,
  formatAsrLimitMb,
  isRetryableAsrHttpStatus,
  resolveAsrMaxUploadBytes,
  resolveAsrSourceDownloadCapBytes,
  shouldAcceptTranscodedOutput
} from './AsrAudioPolicy';
import { BiliVideoApi } from './BiliVideoApi';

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
  truncated?: boolean;
  extractedFromReasoning?: boolean;
  retried?: boolean;
}

export interface ThinkSplitResult {
  content: string;
  reasoning: string;
}

interface ChatPassResult {
  ok: boolean;
  statusCode: number;
  content: string;
  reasoning: string;
  finishReason: string;
  error: string;
}

export interface SummaryPassResult {
  content: string;
  reasoning: string;
  finishReason: string;
  statusCode: number;
}

export const ASR_LOCAL_TRACK_ID: string = 'asr_local';

export interface AsrCachedSubtitleRecord {
  bvid: string;
  cid: number;
  model: string;
  updatedAt: number;
  truncated: boolean;
  estimatedTimestamps: boolean;
  cues: SubtitleCue[];
}

interface AsrCacheFileEntry {
  path: string;
  mtime: number;
}

export interface AsrTranscribeResult {
  ok: boolean;
  cues: SubtitleCue[];
  error: string;
  truncated?: boolean;
  estimatedTimestamps?: boolean;
  limitMb?: number;
  compressedTo64k?: boolean;
  uploadBytes?: number;
}

interface AsrUploadAttempt {
  ok: boolean;
  cues: SubtitleCue[];
  error: string;
  truncated?: boolean;
  estimatedTimestamps?: boolean;
  statusCode: number;
}

interface AsrDownloadedSource {
  filePath: string;
  bytes: number;
  rawTotalBytes: number;
  truncated: boolean;
  candidate: AsrAudioSourceCandidate;
}

const ASR_CACHE_SUBDIR: string = 'asr_subtitles';
const ASR_TMP_SUBDIR: string = 'asr_tmp';
const ASR_CACHE_MAX_ENTRIES: number = 50;
const ASR_RETRY_DELAY_MS: number = 1500;

class AsrBoundedFileWriteStream implements rcp.SyncWriteStream {
  private fd: number;
  private capBytes: number;
  private onOverflow?: () => void;
  writtenBytes: number = 0;
  exceededCap: boolean = false;

  constructor(fd: number, capBytes: number, onOverflow?: () => void) {
    this.fd = fd;
    this.capBytes = capBytes;
    this.onOverflow = onOverflow;
  }

  writeSync(buffer: ArrayBuffer): number {
    const len: number = buffer.byteLength;
    if (len <= 0) {
      return 0;
    }
    if (this.writtenBytes >= this.capBytes) {
      this.exceededCap = true;
      if (this.onOverflow !== undefined) {
        this.onOverflow();
      }
      return len;
    }
    const remain: number = this.capBytes - this.writtenBytes;
    try {
      if (len <= remain) {
        fileIo.writeSync(this.fd, buffer);
        this.writtenBytes += len;
      } else {
        fileIo.writeSync(this.fd, buffer.slice(0, remain));
        this.writtenBytes += remain;
        this.exceededCap = true;
        if (this.onOverflow !== undefined) {
          this.onOverflow();
        }
      }
    } catch (_we) {
      return 0;
    }
    return len;
  }
}

function sleepMs(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(() => { resolve(); }, ms);
  });
}

function safeUnlinkFile(path: string): void {
  if (path === '') {
    return;
  }
  try {
    if (fileIo.accessSync(path)) {
      fileIo.unlinkSync(path);
    }
  } catch (_e) {
  }
}

function parseContentRangeTotalBytes(headers: rcp.ResponseHeaders | undefined): number {
  if (headers === undefined) {
    return 0;
  }
  const crObj: Object | undefined = headers['content-range'];
  const crStr: string = typeof crObj === 'string' ? crObj : '';
  const slashIdx: number = crStr.indexOf('/');
  if (slashIdx < 0) {
    return 0;
  }
  const totalNum: number = Number(crStr.substring(slashIdx + 1).trim());
  return Number.isFinite(totalNum) && totalNum > 0 ? totalNum : 0;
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

function decodeRcpResponseUtf8(resp: rcp.Response): string {
  if (resp.body !== undefined && resp.body.byteLength > 0) {
    try {
      const dec: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
      const decoded: string = dec.decodeToString(new Uint8Array(resp.body));
      if (decoded !== '') {
        return decoded;
      }
    } catch (_e) {
    }
  }
  return resp.toString() ?? '';
}

function extractReasoningField(obj: Record<string, Object> | null): string {
  if (obj === null) {
    return '';
  }
  const fields: string[] = ['reasoning_content', 'reasoning', 'thought', 'reasoning_text'];
  for (let i = 0; i < fields.length; i++) {
    const val: string = asStr(obj[fields[i]]);
    if (val !== '') {
      return val;
    }
  }
  return '';
}

/** 从 OpenAI / 兼容网关的 message 对象提取文本正文与思考过程（同时兼容字符串 content 与多模态块数组） */
export function extractMessageContentAndReasoning(msg: Record<string, Object> | null): ThinkSplitResult {
  if (msg === null) {
    return { content: '', reasoning: '' };
  }
  let reasoning: string = extractReasoningField(msg);
  const rawField: Object | undefined = msg['content'];
  if (typeof rawField === 'string') {
    return { content: rawField, reasoning: reasoning };
  }
  if (!Array.isArray(rawField)) {
    return { content: '', reasoning: reasoning };
  }
  let contentOut: string = '';
  for (let i = 0; i < rawField.length; i++) {
    const part: Record<string, Object> | null = asObj(rawField[i] as Object);
    if (part === null) {
      continue;
    }
    const kind: string = asStr(part['type']).toLowerCase();
    if (kind === 'thinking' || kind === 'reasoning' || kind === 'thought') {
      const rTxt: string = asStr(part['thinking']) || asStr(part['reasoning']) || asStr(part['text']) || asStr(part['content']);
      if (rTxt !== '') {
        reasoning = reasoning !== '' ? (reasoning + '\n' + rTxt) : rTxt;
      }
    } else {
      const cTxt: string = asStr(part['text']) || asStr(part['content']);
      if (cTxt !== '') {
        contentOut += cTxt;
      }
    }
  }
  return { content: contentOut, reasoning: reasoning };
}

/** 剥离内联 `<think>`/`<thinking>`/`<thought>` 标签（大小写无关，且兼容服务端模板预填开标签后仅出现孤立 `</think>`） */
export function splitInlineThinkTags(rawContent: string, allowUnclosed: boolean): ThinkSplitResult {
  let content: string = rawContent;
  let extractedReasoning: string = '';
  const openTags: string[] = ['<think>', '<thinking>', '<thought>'];
  const closeTags: string[] = ['</think>', '</thinking>', '</thought>'];
  for (let t = 0; t < openTags.length; t++) {
    const openTag: string = openTags[t];
    const closeTag: string = closeTags[t];
    let guard: number = 0;
    while (guard < 8) {
      guard++;
      const low: string = content.toLowerCase();
      const openIdx: number = low.indexOf(openTag);
      const firstCloseIdx: number = low.indexOf(closeTag);
      // 孤立闭合标签（vLLM / Ollama / 中转网关在 prompt 模板预填了 <think>，模型输出直接以思考文本 + </think> 开头）
      if (firstCloseIdx >= 0 && (openIdx < 0 || firstCloseIdx < openIdx)) {
        const thinkPart: string = content.substring(0, firstCloseIdx).trim();
        const after: string = content.substring(firstCloseIdx + closeTag.length);
        if (thinkPart !== '') {
          extractedReasoning = extractedReasoning !== '' ? (extractedReasoning + '\n' + thinkPart) : thinkPart;
        }
        content = after.trimStart();
        continue;
      }
      if (openIdx < 0) {
        break;
      }
      const closeIdx: number = low.indexOf(closeTag, openIdx + openTag.length);
      if (closeIdx > openIdx) {
        const thinkPart: string = content.substring(openIdx + openTag.length, closeIdx).trim();
        const before: string = content.substring(0, openIdx);
        const after: string = content.substring(closeIdx + closeTag.length);
        if (thinkPart !== '') {
          extractedReasoning = extractedReasoning !== '' ? (extractedReasoning + '\n' + thinkPart) : thinkPart;
        }
        content = (before + after).trimStart();
      } else if (allowUnclosed) {
        const thinkPart: string = content.substring(openIdx + openTag.length).trim();
        const before: string = content.substring(0, openIdx).trim();
        if (thinkPart !== '') {
          extractedReasoning = extractedReasoning !== '' ? (extractedReasoning + '\n' + thinkPart) : thinkPart;
        }
        content = before;
        break;
      } else {
        break;
      }
    }
  }
  return { content: content, reasoning: extractedReasoning };
}

function stripSummaryCodeFence(raw: string): string {
  const s: string = raw.trim();
  const closedMatch: RegExpMatchArray | null = s.match(/```[a-zA-Z0-9_-]*\s*([\s\S]*?)```/);
  if (closedMatch !== null && closedMatch[1] !== undefined) {
    const inner: string = closedMatch[1].trim();
    if (inner.indexOf('{') >= 0 || inner.indexOf('[') >= 0) {
      return inner;
    }
  }
  if (s.startsWith('```')) {
    return s.replace(/^```[a-zA-Z0-9_-]*\s*/, '').replace(/\s*```$/, '').trim();
  }
  return s;
}

/** 解析非流式摘要接口响应体（同时兼容标准 JSON 与强制返回 SSE `data:` 帧的中转网关） */
export function parseSummaryResponseBody(rawText: string, statusCode: number): SummaryPassResult {
  const trimmed: string = rawText.replace(/^\uFEFF/, '').trim();
  if (trimmed === '') {
    return { content: '', reasoning: '', finishReason: '', statusCode: statusCode };
  }
  let rawContent: string = '';
  let reasoning: string = '';
  let finishReason: string = '';

  if (trimmed.startsWith('data:') || trimmed.indexOf('\ndata:') >= 0) {
    const lines: string[] = trimmed.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const ln: string = lines[i].trim();
      if (!ln.startsWith('data:')) {
        continue;
      }
      const dataStr: string = ln.substring(5).trim();
      if (dataStr === '' || dataStr === '[DONE]') {
        continue;
      }
      try {
        const obj = JSON.parse(dataStr) as Record<string, Object>;
        const choices = obj['choices'];
        if (Array.isArray(choices) && choices.length > 0) {
          const c0: Record<string, Object> | null = asObj(choices[0] as Object);
          if (c0 !== null) {
            const fr: string = asStr(c0['finish_reason']);
            if (fr !== '') {
              finishReason = fr;
            }
            const delta: Record<string, Object> | null = asObj(c0['delta']) ?? asObj(c0['message']);
            if (delta !== null) {
              const extracted: ThinkSplitResult = extractMessageContentAndReasoning(delta);
              if (extracted.reasoning !== '') {
                reasoning += extracted.reasoning;
              }
              if (extracted.content !== '') {
                rawContent += extracted.content;
              }
            }
          }
        }
      } catch (_se) {
      }
    }
  } else {
    const root = JSON.parse(trimmed) as Record<string, Object>;
    const choices = root['choices'];
    if (!Array.isArray(choices) || choices.length === 0) {
      return { content: '', reasoning: '', finishReason: '', statusCode: statusCode };
    }
    const first: Record<string, Object> | null = asObj(choices[0] as Object);
    finishReason = first !== null ? asStr(first['finish_reason']) : '';
    const msg: Record<string, Object> | null = first !== null ? asObj(first['message']) : null;
    const extracted: ThinkSplitResult = extractMessageContentAndReasoning(msg);
    rawContent = extracted.content;
    reasoning = extracted.reasoning.trim();
  }

  const split: ThinkSplitResult = splitInlineThinkTags(rawContent, true);
  if (split.reasoning !== '') {
    reasoning = reasoning !== '' ? (reasoning + '\n' + split.reasoning) : split.reasoning;
  }
  const content: string = stripSummaryCodeFence(split.content);
  return {
    content: content,
    reasoning: reasoning.trim(),
    finishReason: finishReason,
    statusCode: statusCode
  };
}

function summaryRichnessScore(item: AiSummaryItem | null): number {
  if (item === null || looksLikeAiSummaryJson(item.summary)) {
    return -1;
  }
  let pts: number = 0;
  for (let i = 0; i < item.outline.length; i++) {
    pts += item.outline[i].points.length;
  }
  return item.outline.length * 1000 + pts * 120 + Math.min(200, item.summary.length);
}

/**
 * 兜底正文提取：当推理模型重试后仍仅输出思考过程（正文为空）时，
 * 尝试从思考过程中提取明确的最终结论段或结构化时间轴要点；若纯为未完成的草稿则返回空串交由 UI 展开原文并引导重试。
 */
function extractAnswerFromReasoning(rawReasoning: string): string {
  const text: string = rawReasoning.trim();
  if (text.length < 30) {
    return '';
  }
  const markers: string[] = [
    '最终回答：', '最终回答:', '最终答案：', '最终答案:', '最终回复：', '最终回复:',
    '最终输出：', '最终输出:', '正文如下：', '正文如下:', '回答如下：', '回答如下:',
    '总结如下：', '总结如下:', '整理如下：', '整理如下:', '最终总结：', '最终总结:',
    'Final Answer:', 'Final Answer：', 'Answer:'
  ];
  let bestPos: number = -1;
  let bestLen: number = 0;
  for (let i = 0; i < markers.length; i++) {
    const pos: number = text.lastIndexOf(markers[i]);
    if (pos > bestPos) {
      bestPos = pos;
      bestLen = markers[i].length;
    }
  }
  if (bestPos >= 0) {
    const tail: string = text.substring(bestPos + bestLen).trim();
    if (tail.length >= 20) {
      return tail;
    }
  }

  // 若思考过程末尾包含连续的时间戳要点行（如 [01:23] ... 或 - 01:23 ...），提炼为可直接阅读和跳转的正文
  const lines: string[] = text.split('\n');
  const tsLines: string[] = [];
  const tsRe: RegExp = /(?:^|\s|[-*•\d.、）)])(?:\[|【)?(?:\d{1,2}[:：])?\d{1,2}[:：]\d{2}(?:\]|】)?/;
  for (let i = 0; i < lines.length; i++) {
    const ln: string = lines[i].trim();
    if (ln.length >= 8 && tsRe.test(ln)) {
      tsLines.push(ln);
    }
  }
  if (tsLines.length >= 3) {
    const picked: string[] = tsLines.length > 16 ? tsLines.slice(tsLines.length - 16) : tsLines;
    return picked.join('\n');
  }
  return '';
}

function isLegacyOrFallbackPlaceholder(m: AiChatMessage): boolean {
  if (m.reasoningFallback === true) {
    return true;
  }
  const c: string = m.content.trim();
  return c === '' || c === '（模型仅输出了思考过程，未返回正文）';
}

function isLocalPlaintextHttpHost(hostRaw: string): boolean {
  const host: string = hostRaw.trim().toLowerCase();
  if (host === 'localhost' || host === '127.0.0.1' || host === '[::1]') {
    return true;
  }
  return /^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(host) ||
    /^192\.168\.\d{1,3}\.\d{1,3}$/.test(host) ||
    /^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$/.test(host);
}

function isAllowedAiEndpointUrl(url: string): boolean {
  const lower: string = url.trim().toLowerCase();
  if (lower.startsWith('https://')) {
    return true;
  }
  if (lower.startsWith('http://')) {
    const m: RegExpExecArray | null = /^http:\/\/([^\/:?#]+)/i.exec(url.trim());
    if (m !== null && m[1] !== undefined) {
      return isLocalPlaintextHttpHost(m[1]);
    }
  }
  return false;
}

function normalizeEndpoint(base: string, suffix: string): string {
  const clean: string = base.trim().replace(/\/+$/, '');
  if (clean === '' || !isAllowedAiEndpointUrl(clean)) {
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

function extractUrlHost(raw: string): string {
  const clean: string = raw.trim().toLowerCase();
  const m: RegExpExecArray | null = /^https?:\/\/([^\/:?#]+)/.exec(clean);
  return m !== null && m[1] !== undefined ? m[1] : '';
}

function stripAsrSpecialTags(raw: string): string {
  return raw.replace(/<\|[^|>]+\|>/g, ' ').replace(/\s+/g, ' ').trim();
}

function splitPlainTranscriptToCues(rawText: string, durationSec: number): SubtitleCue[] {
  const cleaned: string = stripAsrSpecialTags(rawText);
  if (cleaned === '') {
    return [];
  }
  const pieces: string[] = [];
  let buf: string = '';
  for (let i = 0; i < cleaned.length; i++) {
    const ch: string = cleaned.charAt(i);
    buf += ch;
    const isBreak: boolean = ch === '。' || ch === '！' || ch === '？' || ch === '!' || ch === '?' || ch === '\n';
    const isSoftBreak: boolean = (ch === '，' || ch === ',' || ch === '；' || ch === ';') && buf.length >= 42;
    if ((isBreak && buf.trim().length >= 8) || isSoftBreak || buf.length >= 85) {
      const s: string = buf.trim();
      if (s !== '') {
        pieces.push(s);
      }
      buf = '';
    }
  }
  if (buf.trim() !== '') {
    pieces.push(buf.trim());
  }
  if (pieces.length === 0) {
    return [];
  }
  const totalSec: number = durationSec > 0 ? durationSec : Math.max(10, pieces.length * 4);
  let totalChars: number = 0;
  for (let i = 0; i < pieces.length; i++) {
    totalChars += Math.max(1, pieces[i].length);
  }
  const cues: SubtitleCue[] = [];
  let cursorSec: number = 0;
  for (let i = 0; i < pieces.length; i++) {
    const span: number = (Math.max(1, pieces[i].length) / totalChars) * totalSec;
    const fromSec: number = cursorSec;
    const toSec: number = Math.min(totalSec, cursorSec + Math.max(0.5, span));
    cues.push({
      fromSec: Math.round(fromSec * 10) / 10,
      toSec: Math.round(toSec * 10) / 10,
      content: pieces[i]
    });
    cursorSec = toSec;
  }
  return cues;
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
  /** 获取有效的语音转写 API Key（留空且与 AI 总结同源服务商时自动复用 aiApiKey） */
  static effectiveAsrApiKey(cfg: AppSettings): string {
    const own: string = cfg.asrApiKey.trim();
    if (own !== '') {
      return own;
    }
    const asrHost: string = extractUrlHost(cfg.asrBaseUrl);
    const aiHost: string = extractUrlHost(cfg.aiBaseUrl);
    if (asrHost !== '' && asrHost === aiHost && cfg.aiApiKey.trim() !== '') {
      return cfg.aiApiKey.trim();
    }
    return '';
  }

  /** 获取语音转写结果磁盘缓存目录（归属 cacheDir，同步纳入「清除缓存」） */
  private static asrCacheDirPath(): string {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || ctx.cacheDir === '') {
      return '';
    }
    return ctx.cacheDir + '/' + ASR_CACHE_SUBDIR;
  }

  private static asrCacheFilePath(bvid: string, cid: number): string {
    const dir: string = AiClientApi.asrCacheDirPath();
    if (dir === '' || cid <= 0) {
      return '';
    }
    const safeBvid: string = bvid.trim().replace(/[^a-zA-Z0-9_-]/g, '');
    if (safeBvid === '') {
      return '';
    }
    return dir + '/' + safeBvid + '_' + String(Math.floor(cid)) + '.json';
  }

  /** 读取当前视频/分 P 的本地语音转写字幕缓存（损坏或无有效片段时安全返回 null） */
  static loadAsrSubtitleCache(bvid: string, cid: number): AsrCachedSubtitleRecord | null {
    const path: string = AiClientApi.asrCacheFilePath(bvid, cid);
    if (path === '') {
      return null;
    }
    try {
      if (!fileIo.accessSync(path)) {
        return null;
      }
      const raw: string = fileIo.readTextSync(path);
      if (raw.trim() === '') {
        return null;
      }
      const parsed = JSON.parse(raw) as Record<string, Object>;
      if (parsed === null || typeof parsed !== 'object') {
        return null;
      }
      const rawCues = parsed['cues'];
      if (!Array.isArray(rawCues) || rawCues.length === 0) {
        return null;
      }
      const cues: SubtitleCue[] = [];
      for (let i = 0; i < rawCues.length; i++) {
        const co: Record<string, Object> | null = asObj(rawCues[i] as Object);
        if (co === null) {
          continue;
        }
        const content: string = asStr(co['content']).trim();
        const fromSec: number = Number(co['fromSec'] ?? 0);
        const toSec: number = Number(co['toSec'] ?? fromSec);
        if (content !== '' && Number.isFinite(fromSec) && Number.isFinite(toSec)) {
          cues.push({
            fromSec: Math.max(0, fromSec),
            toSec: Math.max(Math.max(0, fromSec), toSec),
            content: content
          });
        }
      }
      if (cues.length === 0) {
        return null;
      }
      const updatedAtRaw: number = Number(parsed['updatedAt'] ?? 0);
      return {
        bvid: asStr(parsed['bvid'], bvid),
        cid: Math.floor(cid),
        model: asStr(parsed['model']),
        updatedAt: Number.isFinite(updatedAtRaw) && updatedAtRaw > 0 ? updatedAtRaw : Date.now(),
        truncated: parsed['truncated'] === true,
        estimatedTimestamps: parsed['estimatedTimestamps'] === true,
        cues: cues
      };
    } catch (_e) {
      return null;
    }
  }

  /** 将语音转写结果写入本地磁盘缓存，并按 mtime 执行最多 50 条 LRU 淘汰 */
  static saveAsrSubtitleCache(record: AsrCachedSubtitleRecord): void {
    if (record.cues.length === 0 || record.cid <= 0 || record.bvid.trim() === '') {
      return;
    }
    const dir: string = AiClientApi.asrCacheDirPath();
    const path: string = AiClientApi.asrCacheFilePath(record.bvid, record.cid);
    if (dir === '' || path === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
      const payload: string = JSON.stringify(record);
      const f: fileIo.File = fileIo.openSync(
        path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY
      );
      try {
        fileIo.writeSync(f.fd, payload);
      } finally {
        fileIo.closeSync(f);
      }
      AiClientApi.trimAsrSubtitleCacheLru(dir);
    } catch (_e) {
    }
  }

  private static trimAsrSubtitleCacheLru(dir: string): void {
    try {
      const names: string[] = fileIo.listFileSync(dir);
      if (names.length <= ASR_CACHE_MAX_ENTRIES) {
        return;
      }
      const entries: AsrCacheFileEntry[] = [];
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        if (!name.endsWith('.json')) {
          continue;
        }
        const full: string = dir + '/' + name;
        try {
          const st: fileIo.Stat = fileIo.statSync(full);
          entries.push({ path: full, mtime: st.mtime });
        } catch (_se) {
        }
      }
      if (entries.length <= ASR_CACHE_MAX_ENTRIES) {
        return;
      }
      entries.sort((a: AsrCacheFileEntry, b: AsrCacheFileEntry) => a.mtime - b.mtime);
      const removeCount: number = entries.length - ASR_CACHE_MAX_ENTRIES;
      for (let i = 0; i < removeCount; i++) {
        try {
          fileIo.unlinkSync(entries[i].path);
        } catch (_ue) {
        }
      }
    } catch (_e) {
    }
  }

  /** 检查用户是否已完整配置并开启语音转写 */
  static hasAsrConfig(cfg: AppSettings): boolean {
    if (!cfg.asrEnabled) {
      return false;
    }
    const ep: string = normalizeEndpoint(cfg.asrBaseUrl, '/audio/transcriptions');
    return ep !== '' && cfg.asrModel.trim() !== '' && AiClientApi.effectiveAsrApiKey(cfg) !== '';
  }

  /** 拉取 B 站视频自带 CC / AI 字幕时间轴（严格按中文优先级排序，无中文时回退首条可用轨道） */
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
    const tracks: SubtitleTrackMeta[] = [];
    for (let i = 0; i < subs.length; i++) {
      const item: Record<string, Object> | null = asObj(subs[i] as Object);
      const parsedSub: SubtitleTrackMeta | null = parseBiliSubtitleTrackMeta(item);
      if (parsedSub !== null) {
        tracks.push(parsedSub);
      }
    }
    if (tracks.length === 0) {
      return [];
    }
    const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(tracks);
    const pickedUrl: string = zhIdx >= 0 ? tracks[zhIdx].url : tracks[0].url;
    if (pickedUrl === '') {
      return [];
    }
    return await BiliVideoApi.fetchSubtitleCuesByUrl(pickedUrl);
  }

  /** 获取语音转写临时音轨目录（位于 cacheDir，用完即删并自动清理陈旧临时文件） */
  private static asrTmpDirPath(): string {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || ctx.cacheDir === '') {
      return '';
    }
    return ctx.cacheDir + '/' + ASR_TMP_SUBDIR;
  }

  private static prepareAsrTmpDir(): string {
    const dir: string = AiClientApi.asrTmpDirPath();
    if (dir === '') {
      return '';
    }
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      } else {
        const names: string[] = fileIo.listFileSync(dir);
        const staleBeforeSec: number = Math.floor(Date.now() / 1000) - 1800;
        for (let i = 0; i < names.length; i++) {
          const full: string = dir + '/' + names[i];
          try {
            const st: fileIo.Stat = fileIo.statSync(full);
            if (st.mtime > 0 && st.mtime < staleBeforeSec) {
              fileIo.unlinkSync(full);
            }
          } catch (_se) {
          }
        }
      }
      return dir;
    } catch (_e) {
      return '';
    }
  }

  private static async downloadAsrAudioToFile(
    candidates: AsrAudioSourceCandidate[],
    uploadLimitBytes: number,
    srcPath: string
  ): Promise<AsrDownloadedSource | null> {
    for (let i = 0; i < candidates.length; i++) {
      const cand: AsrAudioSourceCandidate = candidates[i];
      const u: string = cand.url.trim();
      if (u === '') {
        continue;
      }
      const capBytes: number = resolveAsrSourceDownloadCapBytes(
        uploadLimitBytes,
        cand.bandwidthBps,
        cand.trackId,
        cand.codecs
      );
      const timeoutCfg: AsrDownloadTimeout = computeAsrDownloadTimeoutMs(capBytes);
      let sess: rcp.Session | null = null;
      let outFile: fileIo.File | null = null;
      let abortedOnCap: boolean = false;
      try {
        safeUnlinkFile(srcPath);
        outFile = fileIo.openSync(
          srcPath,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.READ_WRITE
        );
        sess = rcp.createSession({
          requestConfiguration: {
            transfer: {
              timeout: {
                connectMs: timeoutCfg.connectMs,
                transferMs: timeoutCfg.transferMs,
                inactivityMs: timeoutCfg.inactivityMs
              },
              autoRedirect: true,
              maxAutoRedirects: 6
            }
          }
        });
        const reqHdrs: rcp.RequestHeaders = {
          'user-agent': BILI_WEB_UA,
          'referer': BILI_REFERER,
          'accept': '*/*',
          'range': 'bytes=0-' + String(capBytes - 1)
        };
        const req: rcp.Request = new rcp.Request(u, 'GET', reqHdrs);
        const sessRef: rcp.Session = sess;
        const writer: AsrBoundedFileWriteStream = new AsrBoundedFileWriteStream(
          outFile.fd,
          capBytes,
          () => {
            if (!abortedOnCap) {
              abortedOnCap = true;
              try {
                sessRef.cancel(req);
              } catch (_ce) {
              }
            }
          }
        );
        req.destination = { kind: 'stream', stream: writer };

        let statusCode: number = 0;
        let totalRemoteBytes: number = 0;
        try {
          const resp: rcp.Response = await sess.fetch(req);
          statusCode = resp.statusCode;
          totalRemoteBytes = parseContentRangeTotalBytes(resp.headers);
        } catch (_fetchErr) {
          if (abortedOnCap && writer.writtenBytes > 0) {
            statusCode = 206;
          } else {
            statusCode = 0;
          }
        }

        if (outFile !== null) {
          try {
            fileIo.closeSync(outFile);
          } catch (_ce) {
          }
          outFile = null;
        }

        if ((statusCode === 200 || statusCode === 206) && writer.writtenBytes > 0) {
          const truncatedByRange: boolean = writer.exceededCap ||
            (totalRemoteBytes > 0 && totalRemoteBytes > writer.writtenBytes);
          return {
            filePath: srcPath,
            bytes: writer.writtenBytes,
            rawTotalBytes: totalRemoteBytes > 0 ? totalRemoteBytes : writer.writtenBytes,
            truncated: truncatedByRange,
            candidate: cand
          };
        }
        safeUnlinkFile(srcPath);
      } catch (_e) {
        if (outFile !== null) {
          try {
            fileIo.closeSync(outFile);
          } catch (_ce) {
          }
          outFile = null;
        }
        safeUnlinkFile(srcPath);
      } finally {
        if (outFile !== null) {
          try {
            fileIo.closeSync(outFile);
          } catch (_ce) {
          }
        }
        if (sess !== null) {
          try {
            sess.close();
          } catch (_ce) {
          }
        }
      }
    }
    return null;
  }

  /**
   * 下载视频音频轨并调用用户配置的兼容 OpenAI `/audio/transcriptions` 语音转写服务：
   * - 支持硅基流动 SenseVoiceSmall（50MB 上限）、OpenAI Whisper（自动适配 24MB）、阿里云百炼及自定义兼容接口；
   * - 音频全程落盘流式收发（零大块 JS ArrayBuffer 拷贝），对高于 64kbps 或超上限音轨自动本地转码至 64kbps AAC（.m4a），
   *   转码失败或无体积收益时自动回退原音轨并在上限内安全截断；
   * - 按上传体积动态放宽超时（120s~300s），并对瞬态网络/限流/网关错误（429/502/503/504）自动重试一次，
   *   遇 HTTP 413 且当前体积大于 24MB 时自动压至 24MB 降级重试一次。
   */
  static async transcribeVideoAudio(
    cfg: AppSettings,
    audioUrls: string[],
    durationSec: number,
    onStage?: (hint: string) => void,
    manualTrigger: boolean = false,
    audioCandidates?: AsrAudioSourceCandidate[]
  ): Promise<AsrTranscribeResult> {
    if (!cfg.asrEnabled) {
      return { ok: false, cues: [], error: '未开启语音转写' };
    }
    const endpoint: string = normalizeEndpoint(cfg.asrBaseUrl, '/audio/transcriptions');
    const model: string = cfg.asrModel.trim();
    const apiKey: string = AiClientApi.effectiveAsrApiKey(cfg);
    if (endpoint === '' || model === '' || apiKey === '') {
      return { ok: false, cues: [], error: '请先在「设置 / AI 总结与语音转写」补全转写地址、模型与 API Key' };
    }

    const candidates: AsrAudioSourceCandidate[] = [];
    if (audioCandidates !== undefined && audioCandidates.length > 0) {
      for (let i = 0; i < audioCandidates.length; i++) {
        if (audioCandidates[i].url.trim() !== '') {
          candidates.push(audioCandidates[i]);
        }
      }
    } else {
      for (let i = 0; i < audioUrls.length; i++) {
        const u: string = audioUrls[i].trim();
        if (u !== '') {
          candidates.push({ url: u, trackId: 0, bandwidthBps: 0, codecs: '' });
        }
      }
    }
    if (candidates.length === 0) {
      return { ok: false, cues: [], error: '暂未获取到视频音频流，请稍后重试' };
    }

    const uploadLimitBytes: number = resolveAsrMaxUploadBytes(cfg.asrBaseUrl);
    let effectiveLimitMb: number = formatAsrLimitMb(uploadLimitBytes);
    const tmpDir: string = AiClientApi.prepareAsrTmpDir();
    if (tmpDir === '') {
      return { ok: false, cues: [], error: '缓存目录不可用，无法准备音频转写' };
    }

    const jobTag: string = String(Date.now()) + '_' + String(Math.floor(Math.random() * 100000));
    const srcPath: string = tmpDir + '/asr_src_' + jobTag + '.m4a';
    const dstPath: string = tmpDir + '/asr_64k_' + jobTag + '.m4a';
    const retry413Path: string = tmpDir + '/asr_24m_' + jobTag + '.m4a';

    try {
      if (onStage !== undefined) {
        onStage(manualTrigger ? '正在拉取音频流准备语音转写...' : '暂无官方字幕，正在拉取音频流准备转写...');
      }

      const downloaded: AsrDownloadedSource | null = await AiClientApi.downloadAsrAudioToFile(
        candidates,
        uploadLimitBytes,
        srcPath
      );
      if (downloaded === null || downloaded.bytes <= 0) {
        return { ok: false, cues: [], error: '音频流下载失败，无法执行语音转写' };
      }

      let uploadPath: string = downloaded.filePath;
      let uploadBytes: number = downloaded.bytes;
      let truncated: boolean = downloaded.truncated;
      let compressedTo64k: boolean = false;
      let effectiveDurationSec: number = computeEffectiveAsrDurationSec(
        durationSec,
        0,
        downloaded.bytes,
        downloaded.rawTotalBytes
      );

      const compDecision: AsrCompressionDecision = decideAsrAudioCompression({
        fileBytes: downloaded.bytes,
        durationSec: effectiveDurationSec,
        declaredBandwidthBps: downloaded.candidate.bandwidthBps,
        trackId: downloaded.candidate.trackId,
        codecs: downloaded.candidate.codecs,
        uploadLimitBytes: uploadLimitBytes,
        isContainerWithVideo: downloaded.candidate.codecs === 'mp4_durl'
      });

      if (compDecision.shouldTranscode) {
        if (onStage !== undefined) {
          const srcMbStr: string = (downloaded.bytes / (1024 * 1024)).toFixed(1);
          onStage('正在自动压缩音轨至 64kbps（原 ' + srcMbStr + ' MB）...');
        }
        try {
          const txRes: AudioTranscodeResult = await vrRender.transcodeAudioToAac(
            srcPath,
            dstPath,
            compDecision.targetBitrateBps,
            uploadLimitBytes
          );
          if (txRes !== undefined && txRes !== null && txRes.ok &&
            shouldAcceptTranscodedOutput(downloaded.bytes, txRes.outputBytes, uploadLimitBytes)) {
            uploadPath = dstPath;
            uploadBytes = txRes.outputBytes;
            compressedTo64k = true;
            truncated = downloaded.truncated || txRes.truncated;
            effectiveDurationSec = computeEffectiveAsrDurationSec(
              durationSec,
              txRes.durationMs,
              uploadBytes,
              downloaded.rawTotalBytes
            );
          } else {
            safeUnlinkFile(dstPath);
          }
        } catch (_txErr) {
          safeUnlinkFile(dstPath);
        }
      }

      // 压缩失败或未启用压码但原文件仍超过上传上限时，优雅截断原文件至上限作为兜底
      if (uploadBytes > uploadLimitBytes) {
        try {
          fileIo.truncateSync(uploadPath, uploadLimitBytes);
          uploadBytes = uploadLimitBytes;
          truncated = true;
          effectiveDurationSec = computeEffectiveAsrDurationSec(
            durationSec,
            0,
            uploadBytes,
            downloaded.rawTotalBytes > uploadBytes ? downloaded.rawTotalBytes : downloaded.bytes
          );
        } catch (_trErr) {
          return {
            ok: false,
            cues: [],
            error: '音频超出 ' + String(effectiveLimitMb) + 'MB 上限且压缩截断失败'
          };
        }
      }

      const lowModel: string = model.toLowerCase();
      const lowBase: string = cfg.asrBaseUrl.trim().toLowerCase();
      // 优先请求 verbose_json 获取逐句精准时间轴（仅对明确不支持 verbose_json 的硅基 SenseVoiceSmall 直发标准请求，其余遇到 400/422 自动回退）
      const isPlainTextOnlySenseVoice: boolean =
        lowBase.indexOf('siliconflow') >= 0 && lowModel.indexOf('sensevoice') >= 0;
      let useVerboseJson: boolean = !isPlainTextOnlySenseVoice;

      const runUpload = async (
        targetFilePath: string,
        targetFileBytes: number,
        withVerbose: boolean,
        curTruncated: boolean,
        curDurationSec: number
      ): Promise<AsrUploadAttempt> => {
        const timeoutCfg: AsrUploadTimeout = computeAsrUploadTimeoutMs(targetFileBytes);
        let asrSess: rcp.Session | null = null;
        try {
          asrSess = rcp.createSession({
            requestConfiguration: {
              transfer: {
                timeout: {
                  connectMs: timeoutCfg.connectMs,
                  transferMs: timeoutCfg.transferMs
                }
              }
            }
          });
          const fileField: rcp.FormFieldFileValue = {
            contentType: 'audio/mp4',
            remoteFileName: 'audio.m4a',
            contentOrPath: targetFilePath
          };
          const formFields: rcp.MultipartFormFields = withVerbose
            ? { 'model': model, 'response_format': 'verbose_json', 'file': fileField }
            : { 'model': model, 'file': fileField };
          const req: rcp.Request = new rcp.Request(
            endpoint,
            'POST',
            {
              'authorization': 'Bearer ' + apiKey,
              'accept': 'application/json, text/plain, */*'
            },
            new rcp.MultipartForm(formFields)
          );
          const resp: rcp.Response = await asrSess.fetch(req);
          const rawText: string = decodeRcpResponseUtf8(resp);
          if (resp.statusCode < 200 || resp.statusCode >= 300) {
            return {
              ok: false,
              cues: [],
              error: '转写接口 HTTP ' + String(resp.statusCode) + (rawText.trim() !== '' ? ('：' + rawText.trim().substring(0, 90)) : ''),
              statusCode: resp.statusCode
            };
          }
          const trimmed: string = rawText.trim();
          if (trimmed === '') {
            return { ok: false, cues: [], error: '语音转写返回为空', statusCode: resp.statusCode };
          }
          const cues: SubtitleCue[] = [];
          let estimatedTimestamps: boolean = false;
          try {
            const parsed = JSON.parse(trimmed) as Record<string, Object>;
            const segs = parsed['segments'];
            if (Array.isArray(segs) && segs.length > 0) {
              for (let i = 0; i < segs.length; i++) {
                const so: Record<string, Object> | null = asObj(segs[i] as Object);
                if (so === null) {
                  continue;
                }
                const t: string = stripAsrSpecialTags(asStr(so['text']));
                if (t !== '') {
                  const st: number = Number(so['start'] ?? 0);
                  const ed: number = Number(so['end'] ?? st);
                  cues.push({
                    fromSec: Number.isFinite(st) ? Math.max(0, st) : 0,
                    toSec: Number.isFinite(ed) ? Math.max(st, ed) : Math.max(0, st),
                    content: t
                  });
                }
              }
            }
            if (cues.length === 0) {
              const plainText: string = asStr(parsed['text']);
              const splitCues: SubtitleCue[] = splitPlainTranscriptToCues(plainText, curDurationSec);
              for (let i = 0; i < splitCues.length; i++) {
                cues.push(splitCues[i]);
              }
              if (cues.length > 0) {
                estimatedTimestamps = true;
              }
            }
          } catch (_e) {
            const splitCues: SubtitleCue[] = splitPlainTranscriptToCues(trimmed, curDurationSec);
            for (let i = 0; i < splitCues.length; i++) {
              cues.push(splitCues[i]);
            }
            if (cues.length > 0) {
              estimatedTimestamps = true;
            }
          }
          if (cues.length === 0) {
            return { ok: false, cues: [], error: '语音转写未识别到有效语音内容', statusCode: resp.statusCode };
          }
          return {
            ok: true,
            cues: cues,
            error: '',
            truncated: curTruncated,
            estimatedTimestamps: estimatedTimestamps,
            statusCode: resp.statusCode
          };
        } catch (e) {
          return { ok: false, cues: [], error: '语音转写请求失败：' + String(e), statusCode: 0 };
        } finally {
          if (asrSess !== null) {
            try {
              asrSess.close();
            } catch (_e) {
            }
          }
        }
      };

      const emitUploadHint = (bytes: number, is64k: boolean, retryNote: string): void => {
        if (onStage === undefined) {
          return;
        }
        const mbStr: string = (bytes / (1024 * 1024)).toFixed(1);
        const tag: string = is64k ? ' · 64kbps' : '';
        if (retryNote !== '') {
          onStage(retryNote + '（' + mbStr + ' MB' + tag + '）...');
        } else {
          onStage('正在调用语音转写模型识别（' + mbStr + ' MB' + tag + '）...');
        }
      };

      emitUploadHint(uploadBytes, compressedTo64k, '');
      let attempt: AsrUploadAttempt = await runUpload(uploadPath, uploadBytes, useVerboseJson, truncated, effectiveDurationSec);

      // 回退 1：服务端不支持 verbose_json（HTTP 400/422）时降级为标准 multipart 重试
      if (!attempt.ok && useVerboseJson && (attempt.statusCode === 400 || attempt.statusCode === 422)) {
        useVerboseJson = false;
        attempt = await runUpload(uploadPath, uploadBytes, false, truncated, effectiveDurationSec);
      }

      // 回退 2：自定义代理或 OpenAI 兼容网关返回 HTTP 413 且当前体积 > 24MB 时，自动收敛至 24MB 重试一次
      if (!attempt.ok && attempt.statusCode === 413 && uploadBytes > ASR_FALLBACK_413_LIMIT_BYTES) {
        effectiveLimitMb = formatAsrLimitMb(ASR_FALLBACK_413_LIMIT_BYTES);
        let shrunkPath: string = uploadPath;
        let shrunkBytes: number = uploadBytes;
        let shrunkDurSec: number = effectiveDurationSec;
        let shrunkOk: boolean = false;
        try {
          const tx24: AudioTranscodeResult = await vrRender.transcodeAudioToAac(
            srcPath,
            retry413Path,
            ASR_TARGET_BITRATE_BPS,
            ASR_FALLBACK_413_LIMIT_BYTES
          );
          if (tx24 !== undefined && tx24 !== null && tx24.ok &&
            tx24.outputBytes >= 256 && tx24.outputBytes <= ASR_FALLBACK_413_LIMIT_BYTES) {
            shrunkPath = retry413Path;
            shrunkBytes = tx24.outputBytes;
            compressedTo64k = true;
            shrunkDurSec = computeEffectiveAsrDurationSec(durationSec, tx24.durationMs, shrunkBytes, downloaded.rawTotalBytes);
            shrunkOk = true;
          } else {
            safeUnlinkFile(retry413Path);
          }
        } catch (_tx413Err) {
          safeUnlinkFile(retry413Path);
        }
        if (!shrunkOk) {
          try {
            fileIo.truncateSync(uploadPath, ASR_FALLBACK_413_LIMIT_BYTES);
            shrunkPath = uploadPath;
            shrunkBytes = ASR_FALLBACK_413_LIMIT_BYTES;
            shrunkDurSec = computeEffectiveAsrDurationSec(durationSec, 0, shrunkBytes, downloaded.rawTotalBytes);
            shrunkOk = true;
          } catch (_tr413Err) {
          }
        }
        if (shrunkOk) {
          uploadPath = shrunkPath;
          uploadBytes = shrunkBytes;
          truncated = true;
          effectiveDurationSec = shrunkDurSec;
          emitUploadHint(uploadBytes, compressedTo64k, '服务端限制单次体积，正自动收敛至 24MB 重试');
          attempt = await runUpload(uploadPath, uploadBytes, useVerboseJson, true, effectiveDurationSec);
        }
      }

      // 回退 3：瞬态网络抖动、限流或上游网关超时（0 / 408 / 429 / 502 / 503 / 504）自动退避重试一次
      if (!attempt.ok && isRetryableAsrHttpStatus(attempt.statusCode)) {
        emitUploadHint(uploadBytes, compressedTo64k, '网络或服务端波动，正在自动重试转写');
        await sleepMs(ASR_RETRY_DELAY_MS);
        attempt = await runUpload(uploadPath, uploadBytes, useVerboseJson, truncated, effectiveDurationSec);
      }

      let finalError: string = attempt.error;
      if (!attempt.ok && attempt.statusCode === 413) {
        finalError = '转写服务端限制单次上传体积（HTTP 413），请确认接口上限或换用支持 50MB 的端点';
      }

      return {
        ok: attempt.ok,
        cues: attempt.cues,
        error: finalError,
        truncated: attempt.truncated,
        estimatedTimestamps: attempt.estimatedTimestamps,
        limitMb: effectiveLimitMb,
        compressedTo64k: compressedTo64k,
        uploadBytes: uploadBytes
      };
    } finally {
      safeUnlinkFile(srcPath);
      safeUnlinkFile(dstPath);
      safeUnlinkFile(retry413Path);
    }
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

  private static async executeSummaryOnce(
    endpoint: string,
    apiKey: string,
    payload: ChatCompletionRequest
  ): Promise<SummaryPassResult | null> {
    let sess: rcp.Session | null = null;
    try {
      sess = rcp.createSession({
        requestConfiguration: {
          transfer: { timeout: { connectMs: 12000, transferMs: 90000 } }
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
      const rawText: string = decodeRcpResponseUtf8(resp);
      if (resp.statusCode < 200 || resp.statusCode >= 300 || rawText === '') {
        return { content: '', reasoning: '', finishReason: '', statusCode: resp.statusCode };
      }
      return parseSummaryResponseBody(rawText, resp.statusCode);
    } catch (_e) {
      return null;
    } finally {
      if (sess !== null) {
        try {
          sess.close();
        } catch (_ce) {
        }
      }
    }
  }

  /** 调用用户配置的 OpenAI 兼容模型生成结构化总结 */
  static async generateCustomSummary(
    cfg: AppSettings,
    bvid: string,
    title: string,
    desc: string,
    cover: string,
    cues: SubtitleCue[],
    transcriptSource: string = 'official'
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
    const sourceLabel: string = transcriptSource === 'asr' ? '语音转写文稿' : '字幕与内容';

    const sysMsg: string =
      '你是高效的中文视频总结助手。请仅输出严格合法的单行 JSON（不要 Markdown 代码块包裹，字符串值内不要出现真实换行，正文引号请用中文「」而不要用未转义英文双引号），结构为：' +
      '{"summary":"一句话总结(40~90字)","outline":[{"title":"章节标题","timestamp":秒数整数,"points":[{"timestamp":秒数整数,"content":"要点1"},{"timestamp":秒数整数,"content":"要点2"}]}]}。' +
      '章节数量控制在 3~6 个，每个章节与每条要点的 timestamp 均取文稿对应秒数整数（无字幕或文稿则按进度合理估算）。';
    const userMsg: string = '视频标题：' + title + '\n\n' + sourceLabel + '：\n' + transcript;

    const payload: ChatCompletionRequest = {
      model: model,
      messages: [
        { role: 'system', content: sysMsg },
        { role: 'user', content: userMsg }
      ],
      temperature: 0.3,
      max_tokens: 4096,
      stream: false
    };
    if (cfg.aiThinkingEffort !== '' && cfg.aiThinkingEffort !== 'auto') {
      payload.reasoning_effort = cfg.aiThinkingEffort;
    }

    let pass: SummaryPassResult | null = await AiClientApi.executeSummaryOnce(endpoint, apiKey, payload);
    if (pass === null) {
      return null;
    }
    let content: string = pass.content;
    let reasoning: string = pass.reasoning;
    let finishReason: string = pass.finishReason;
    let retriedOnce: boolean = false;

    const runConciseRetry = async (extraRule: string, tokenBudget: number): Promise<SummaryPassResult | null> => {
      retriedOnce = true;
      const retryPayload: ChatCompletionRequest = {
        model: model,
        messages: [
          {
            role: 'system',
            content: sysMsg + '\n' + extraRule
          },
          { role: 'user', content: userMsg }
        ],
        temperature: 0.2,
        max_tokens: tokenBudget,
        stream: false
      };
      if (cfg.aiThinkingEffort !== '' && cfg.aiThinkingEffort !== 'auto') {
        retryPayload.reasoning_effort = 'low';
      }
      return await AiClientApi.executeSummaryOnce(endpoint, apiKey, retryPayload);
    };

    // 兜底 1：若推理模型仅输出了思考过程导致正文为空，先尝试直接从思考过程提取 JSON，否则精简思考自动重试一次
    if (content === '' && reasoning !== '') {
      const fromThoughtJson: AiSummaryItem | null = AiClientApi.parseAiJson(reasoning, bvid, title, cover);
      if (fromThoughtJson !== null) {
        return fromThoughtJson;
      }
      const retryPass: SummaryPassResult | null = await runConciseRetry(
        '重要：请大幅精简内部思考过程，确保直接输出最终完整单行 JSON 正文，切勿仅输出思考过程。',
        finishReason === 'length' ? 6144 : 4096
      );
      if (retryPass !== null) {
        if (retryPass.content !== '') {
          content = retryPass.content;
          finishReason = retryPass.finishReason;
        }
        if (retryPass.reasoning !== '' && reasoning === '') {
          reasoning = retryPass.reasoning;
        }
      }
    }

    if (content === '') {
      if (reasoning !== '') {
        const fromThoughtJson: AiSummaryItem | null = AiClientApi.parseAiJson(reasoning, bvid, title, cover);
        if (fromThoughtJson !== null) {
          return fromThoughtJson;
        }
        const extracted: string = extractAnswerFromReasoning(reasoning);
        if (extracted !== '') {
          // 关键防泄漏：思考过程末尾若提取出的是 JSON 片段，必须走解析器而绝不原样裸露到 summary
          const fromExtractedJson: AiSummaryItem | null = AiClientApi.parseAiJson(extracted, bvid, title, cover);
          if (fromExtractedJson !== null) {
            return fromExtractedJson;
          }
          if (!looksLikeAiSummaryJson(extracted)) {
            return {
              bvid: bvid,
              title: title,
              cover: cover,
              summary: extracted.substring(0, 1200),
              outline: [],
              updatedAt: Date.now(),
              source: 'custom'
            };
          }
        }
      }
      return null;
    }

    let bestParsed: AiSummaryItem | null = AiClientApi.parseAiJson(content, bvid, title, cover);
    const contentLooksJson: boolean = looksLikeAiSummaryJson(content);

    // 兜底 2：若首轮因 max_tokens 截断（finish_reason=length）导致章节残缺，或疑似 JSON 却未能解析，自动精简重试一次并择优返回
    const shouldRetryIncompleteJson: boolean = !retriedOnce && (
      (finishReason === 'length' && (bestParsed === null || bestParsed.outline.length <= 1)) ||
      (bestParsed === null && contentLooksJson)
    );
    if (shouldRetryIncompleteJson) {
      const retryPass: SummaryPassResult | null = await runConciseRetry(
        '重要：上一次输出被截断或格式不合法。请精简措辞，直接输出完整闭合的单行标准 JSON（3~5 个章节、每章 2~3 条简明要点，禁止输出任何解释文字或未闭合括号）。',
        finishReason === 'length' ? 6144 : 4096
      );
      if (retryPass !== null && retryPass.content !== '') {
        const retryParsed: AiSummaryItem | null = AiClientApi.parseAiJson(retryPass.content, bvid, title, cover);
        if (summaryRichnessScore(retryParsed) > summaryRichnessScore(bestParsed)) {
          bestParsed = retryParsed;
        }
        if (bestParsed === null && !looksLikeAiSummaryJson(retryPass.content)) {
          content = retryPass.content;
        }
      }
    }

    if (bestParsed !== null) {
      return bestParsed;
    }
    // 兜底：若仍疑似残缺 JSON 文本但无法解析出任何可读摘要，避免把原始 JSON 代码直接裸露到前端
    if (looksLikeAiSummaryJson(content)) {
      return null;
    }
    // 兜底：若模型返回纯文本而非 JSON，也优雅展示出来
    return {
      bvid: bvid,
      title: title,
      cover: cover,
      summary: content.substring(0, 1200),
      outline: [],
      updatedAt: Date.now(),
      source: 'custom'
    };
  }

  private static parseAiJson(raw: string, bvid: string, title: string, cover: string): AiSummaryItem | null {
    return parseAiSummaryPayload(raw, bvid, title, cover, 'custom');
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
      const txt: string = decodeRcpResponseUtf8(resp);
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

  private static async executeSubtitleChatOnce(
    endpoint: string,
    apiKey: string,
    payload: ChatCompletionRequest,
    onDelta: (contentSoFar: string, reasoningSoFar: string) => void
  ): Promise<ChatPassResult> {
    let contentAcc: string = '';
    let reasoningAcc: string = '';
    let finishReason: string = '';
    let sseBuf: string = '';
    let receivedSse: boolean = false;
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

    const extractThinkInline = (allowUnclosed: boolean): void => {
      const split: ThinkSplitResult = splitInlineThinkTags(contentAcc, allowUnclosed);
      if (split.reasoning !== '') {
        reasoningAcc = reasoningAcc !== '' ? (reasoningAcc + '\n' + split.reasoning) : split.reasoning;
      }
      contentAcc = split.content;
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
                if (c0 !== null) {
                  const fr: string = asStr(c0['finish_reason']);
                  if (fr !== '') {
                    finishReason = fr;
                  }
                }
                const delta: Record<string, Object> | null = c0 !== null ? asObj(c0['delta']) : null;
                if (delta !== null) {
                  const deltaExtracted: ThinkSplitResult = extractMessageContentAndReasoning(delta);
                  const rPiece: string = deltaExtracted.reasoning;
                  const cPiece: string = deltaExtracted.content;
                  if (rPiece !== '') {
                    reasoningAcc += rPiece;
                  }
                  if (cPiece !== '') {
                    contentAcc += cPiece;
                    extractThinkInline(false);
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
          transfer: { timeout: { connectMs: 12000, transferMs: 120000 } },
          tracing: {
            httpEventsHandler: {
              onDataReceive: (incoming: ArrayBuffer): number => {
                if (incoming.byteLength > 0) {
                  const txt: string = decoder.decodeToString(new Uint8Array(incoming), { stream: true });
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
      const tailDecoded: string = decoder.decodeToString(new Uint8Array(0), { stream: false });
      if (tailDecoded !== '') {
        consumeSseLines(tailDecoded);
      }
      if (sseBuf.trim() !== '') {
        consumeSseLines('\n');
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        const errBody: string = decodeRcpResponseUtf8(resp);
        return {
          ok: false,
          statusCode: resp.statusCode,
          content: '',
          reasoning: '',
          finishReason: finishReason,
          error: 'HTTP ' + resp.statusCode + (errBody !== '' ? ('：' + errBody.substring(0, 100)) : '')
        };
      }
      if (!receivedSse) {
        const rawText: string = decodeRcpResponseUtf8(resp);
        if (rawText.indexOf('data:') >= 0) {
          consumeSseLines(rawText + '\n');
        } else if (rawText.trim() !== '') {
          try {
            const root = JSON.parse(rawText) as Record<string, Object>;
            const choices = root['choices'];
            if (Array.isArray(choices) && choices.length > 0) {
              const first: Record<string, Object> | null = asObj(choices[0] as Object);
              if (first !== null) {
                const fr: string = asStr(first['finish_reason']);
                if (fr !== '') {
                  finishReason = fr;
                }
              }
              const msg: Record<string, Object> | null = first !== null ? asObj(first['message']) : null;
              if (msg !== null) {
                const extractedMsg: ThinkSplitResult = extractMessageContentAndReasoning(msg);
                reasoningAcc = extractedMsg.reasoning.trim();
                contentAcc = extractedMsg.content.trim();
                extractThinkInline(true);
                onDelta(contentAcc, reasoningAcc);
              }
            }
          } catch (_e) {
          }
        }
      }
      extractThinkInline(true);
      return {
        ok: true,
        statusCode: resp.statusCode,
        content: contentAcc.trim(),
        reasoning: reasoningAcc.trim(),
        finishReason: finishReason,
        error: ''
      };
    } catch (e) {
      extractThinkInline(true);
      return {
        ok: false,
        statusCode: 0,
        content: contentAcc.trim(),
        reasoning: reasoningAcc.trim(),
        finishReason: finishReason,
        error: '请求异常：' + String(e)
      };
    } finally {
      if (sess !== null) {
        try {
          sess.close();
        } catch (_e) {
        }
      }
    }
  }

  /**
   * PiliNara AI 字幕多轮流式对话引擎：
   * - 将视频标题、简介与带时间戳的 CC/AI 字幕注入 system 上下文（无字幕时自动提示并基于标题简介作答）；
   * - 通过 rcp HTTP SSE 流式实时回调正文与思考过程（兼容 DeepSeek R1 `reasoning_content`/`reasoning` 与 `<think>` 标签）；
   * - 提升推理模型默认输出上限至 4096 Token，若首次仅返回思考过程而正文为空，自动精简思考重试一次并支持从思考过程兜底提取正文。
   */
  static async streamSubtitleChat(
    cfg: AppSettings,
    title: string,
    desc: string,
    cues: SubtitleCue[],
    history: AiChatMessage[],
    onDelta: (contentSoFar: string, reasoningSoFar: string) => void,
    transcriptSource: string = 'official',
    onStatus?: (hint: string) => void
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
    const sourceKindLabel: string = transcriptSource === 'asr' ? '语音转写文稿' : '字幕文稿';
    const sysPrompt: string = transcript !== ''
      ? ('你是 B 站视频伴读助手。下面是用户正在观看的视频标题与带时间戳的' + sourceKindLabel + '，请紧扣视频内容回答问题，' +
        '引用具体画面或观点时请在句中标注 `[mm:ss]` 时间戳方便用户点击跳转。\n\n视频标题：' + title +
        (desc !== '' ? ('\n视频简介：' + desc.substring(0, 400)) : '') +
        '\n\n' + sourceKindLabel + '：\n' + transcript)
      : ('你是 B 站视频伴读助手。该视频暂无可用的字幕或语音转写文稿，请礼貌说明并基于视频标题与简介尽可能帮助用户。\n\n视频标题：' +
        title + (desc !== '' ? ('\n视频简介：' + desc.substring(0, 600)) : ''));

    const msgs: ChatMessagePayload[] = [{ role: 'system', content: sysPrompt }];
    const startIdx: number = Math.max(0, history.length - 12);
    for (let i = startIdx; i < history.length; i++) {
      const m: AiChatMessage = history[i];
      if (m.role === 'assistant' && isLegacyOrFallbackPlaceholder(m)) {
        continue;
      }
      if (m.content.trim() !== '') {
        msgs.push({ role: m.role === 'assistant' ? 'assistant' : 'user', content: m.content });
      }
    }

    const payload: ChatCompletionRequest = {
      model: model,
      messages: msgs,
      temperature: 0.4,
      max_tokens: 4096,
      stream: true
    };
    if (cfg.aiThinkingEffort !== '' && cfg.aiThinkingEffort !== 'auto') {
      payload.reasoning_effort = cfg.aiThinkingEffort;
    }

    const firstPass: ChatPassResult = await AiClientApi.executeSubtitleChatOnce(endpoint, apiKey, payload, onDelta);
    if (!firstPass.ok) {
      return {
        ok: false,
        content: firstPass.content,
        reasoning: firstPass.reasoning,
        error: firstPass.error,
        truncated: firstPass.finishReason === 'length'
      };
    }
    if (firstPass.content !== '') {
      return {
        ok: true,
        content: firstPass.content,
        reasoning: firstPass.reasoning,
        error: '',
        truncated: firstPass.finishReason === 'length'
      };
    }
    if (firstPass.reasoning === '') {
      return { ok: false, content: '', reasoning: '', error: '模型返回为空，请检查模型名称与额度' };
    }

    // 兜底重试：首次仅输出了思考过程而正文为空（常见于推理模型思考耗尽输出上限或未切出正文），
    // 自动追加精简思考约束并重试一次，确保尽可能返回完整正文。
    if (onStatus !== undefined) {
      onStatus('模型仅输出思考过程，正在自动重试获取正文...');
    }
    const retryMsgs: ChatMessagePayload[] = [];
    for (let i = 0; i < msgs.length; i++) {
      if (i === 0) {
        retryMsgs.push({
          role: 'system',
          content: msgs[0].content + '\n\n【重要输出要求】请大幅精简内部思考过程，务必在思考结束后输出清晰完整的最终正文回答，不要只输出思考过程。'
        });
      } else {
        retryMsgs.push(msgs[i]);
      }
    }
    const retryPayload: ChatCompletionRequest = {
      model: model,
      messages: retryMsgs,
      temperature: 0.35,
      max_tokens: firstPass.finishReason === 'length' ? 6144 : 4096,
      stream: true
    };
    if (cfg.aiThinkingEffort !== '' && cfg.aiThinkingEffort !== 'auto') {
      retryPayload.reasoning_effort = 'low';
    }

    const secondPass: ChatPassResult = await AiClientApi.executeSubtitleChatOnce(
      endpoint,
      apiKey,
      retryPayload,
      (cNow: string, rNow: string) => {
        onDelta(cNow, rNow !== '' ? rNow : firstPass.reasoning);
      }
    );

    if (secondPass.ok && secondPass.content !== '') {
      return {
        ok: true,
        content: secondPass.content,
        reasoning: secondPass.reasoning !== '' ? secondPass.reasoning : firstPass.reasoning,
        error: '',
        truncated: secondPass.finishReason === 'length',
        retried: true
      };
    }

    // 若自动重试仍仅返回思考过程（或服务端不支持更大 max_tokens），尝试从较完整的思考过程提取最终正文
    const bestReasoning: string = secondPass.reasoning.length > firstPass.reasoning.length
      ? secondPass.reasoning
      : firstPass.reasoning;
    const wasTruncated: boolean = firstPass.finishReason === 'length' || secondPass.finishReason === 'length';
    const extracted: string = extractAnswerFromReasoning(bestReasoning);
    if (extracted !== '') {
      return {
        ok: true,
        content: extracted,
        reasoning: bestReasoning,
        error: '',
        truncated: wasTruncated,
        extractedFromReasoning: true,
        retried: true
      };
    }
    return {
      ok: true,
      content: '',
      reasoning: bestReasoning,
      error: '',
      truncated: wasTruncated,
      extractedFromReasoning: false,
      retried: true
    };
  }
}
