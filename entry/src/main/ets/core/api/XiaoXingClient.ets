import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { BiliHttp } from '../net/BiliHttp';
import { FeedbackClient } from './FeedbackClient';
import {
  DEFAULT_XIAOXING_QUICK_PROMPTS,
  XIAOXING_APP_SLUG,
  XIAOXING_BASE_URL,
  XiaoXingAction,
  XiaoXingHistoryTurnPayload,
  XiaoXingMessage,
  XiaoXingSseFrame,
  XiaoXingStatusInfo,
  normalizeXiaoXingQuestion,
  parseXiaoXingActions,
  parseXiaoXingSseFrame,
  trimXiaoXingHistoryForRequest
} from './XiaoXingHelpers';

const XX_STORE: string = 'balabala_xiaoxing';
const KEY_HISTORY: string = 'chat_history_v1';
const MAX_SAVED_MESSAGES: number = 30;

interface XiaoXingAskContextPayload {
  app_version: string;
  os_version: string;
  device: string;
  settings_summary: string;
  diag_log?: string;
}

interface XiaoXingAskRequestPayload {
  app: string;
  install_id: string;
  question: string;
  history: XiaoXingHistoryTurnPayload[];
  context: XiaoXingAskContextPayload;
  stream: boolean;
}

export interface XiaoXingAskResult {
  ok: boolean;
  content: string;
  actions: XiaoXingAction[];
  dailyLimit: number;
  remainingToday: number;
  latestVersion: string;
  modelLabel: string;
  error: string;
  code: string;
}

function xxStore(): preferences.Preferences | null {
  try {
    const opts: preferences.Options = { name: XX_STORE };
    return preferences.getPreferencesSync(AppCtx.ability(), opts);
  } catch (_e) {
    return null;
  }
}

function decodeUtf8(buf: ArrayBuffer | undefined): string {
  if (buf === undefined || buf.byteLength === 0) {
    return '';
  }
  try {
    const dec: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    return dec.decodeToString(new Uint8Array(buf));
  } catch (_e) {
    return '';
  }
}

function readStr(rec: Record<string, Object>, key: string): string {
  const v: Object | undefined = rec[key];
  return typeof v === 'string' ? v : '';
}

function readNum(rec: Record<string, Object>, key: string, fallback: number): number {
  const v: Object | undefined = rec[key];
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  return fallback;
}

function readBool(rec: Record<string, Object>, key: string, fallback: boolean): boolean {
  const v: Object | undefined = rec[key];
  return typeof v === 'boolean' ? v : fallback;
}

function parseErrorJson(rawText: string, statusCode: number): [string, string] {
  if (rawText.trim().startsWith('{')) {
    try {
      const obj: Record<string, Object> = JSON.parse(rawText) as Record<string, Object>;
      const msg: string = readStr(obj, 'error').trim();
      const code: string = readStr(obj, 'code').trim();
      if (msg !== '') {
        return [msg, code];
      }
    } catch (_e) {
    }
  }
  if (statusCode === 429) {
    return ['请求过于频繁，请次日 0 点后再试，或直接提交反馈工单。', 'RATE_LIMITED'];
  }
  if (statusCode === 503) {
    return ['小行云端模型暂时维护中，请稍后再试或直接提交反馈。', 'ASSISTANT_UNCONFIGURED'];
  }
  return ['请求小行失败（HTTP ' + String(statusCode) + '），请稍后重试。', 'HTTP_ERROR'];
}

function buildClientContext(attachDiagLog: boolean): XiaoXingAskContextPayload {
  const appVer: string = FeedbackClient.appVersion();
  const sysVer: string = deviceInfo.osFullName !== undefined ? deviceInfo.osFullName : '';
  const apiVer: string = String(deviceInfo.sdkApiVersion);
  const deviceName: string = deviceInfo.marketName !== undefined && deviceInfo.marketName !== ''
    ? deviceInfo.marketName
    : deviceInfo.productModel;
  const loggedIn: boolean = BiliHttp.hasLoginCookie();
  const payload: XiaoXingAskContextPayload = {
    app_version: appVer !== '' ? 'v' + appVer : '',
    os_version: sysVer !== '' ? sysVer + ' (API ' + apiVer + ')' : ('API ' + apiVer),
    device: deviceName,
    settings_summary: DiagLog.runtimeSnapshotLine(loggedIn)
  };
  if (attachDiagLog) {
    const lines: string[] = DiagLog.recent(40);
    if (lines.length > 0) {
      payload.diag_log = lines.join('\n').slice(0, 2900);
    }
  }
  return payload;
}

/**
 * 软件内「问小行」云端流式问答客户端：
 * - 直连 https://desk.juo.de5.net/api/public/assistant/*（国内直连，零代理，绝不上传 B 站 Cookie / UID / 密钥）；
 * - 复用 FeedbackClient 的匿名 32 位 hex installId 统计每日免费额度；
 * - 使用 rcp 流式接收 SSE 增量文本与结构化设置跳转/转工单卡片。
 */
export class XiaoXingClient {
  static loadHistory(): XiaoXingMessage[] {
    const p: preferences.Preferences | null = xxStore();
    if (p === null) {
      return [];
    }
    try {
      const raw: string = p.getSync(KEY_HISTORY, '') as string;
      if (raw.trim() === '') {
        return [];
      }
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const out: XiaoXingMessage[] = [];
      const arr: Object[] = parsed as Object[];
      for (let i = 0; i < arr.length; i++) {
        const it: Object = arr[i];
        if (it === null || it === undefined || typeof it !== 'object') {
          continue;
        }
        const rec: Record<string, Object> = it as Record<string, Object>;
        const role: string = readStr(rec, 'role');
        const content: string = readStr(rec, 'content');
        if ((role !== 'user' && role !== 'assistant') || content.trim() === '') {
          continue;
        }
        out.push({
          id: readStr(rec, 'id') || ('xx_' + String(i)),
          role: role,
          content: content,
          createdAt: readNum(rec, 'createdAt', 0),
          actions: parseXiaoXingActions(rec['actions']),
          errorText: readStr(rec, 'errorText')
        });
      }
      return out.slice(-MAX_SAVED_MESSAGES);
    } catch (_e) {
      return [];
    }
  }

  static saveHistory(list: XiaoXingMessage[]): void {
    const p: preferences.Preferences | null = xxStore();
    if (p === null) {
      return;
    }
    try {
      const trimmed: XiaoXingMessage[] = list.slice(-MAX_SAVED_MESSAGES);
      p.putSync(KEY_HISTORY, JSON.stringify(trimmed));
      p.flushSync();
    } catch (_e) {
    }
  }

  static clearHistory(): void {
    const p: preferences.Preferences | null = xxStore();
    if (p === null) {
      return;
    }
    try {
      p.putSync(KEY_HISTORY, '[]');
      p.flushSync();
    } catch (_e) {
    }
  }

  static async fetchStatus(): Promise<XiaoXingStatusInfo> {
    const installId: string = FeedbackClient.installId();
    const url: string = XIAOXING_BASE_URL + '/api/public/assistant/status?app=' +
      encodeURIComponent(XIAOXING_APP_SLUG) + '&install_id=' + encodeURIComponent(installId);
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 10000,
        header: {
          'Accept': 'application/json',
          'X-Install-Id': installId
        }
      });
      const bodyText: string = typeof resp.result === 'string' ? resp.result : '';
      if (resp.responseCode < 200 || resp.responseCode >= 300 || !bodyText.trim().startsWith('{')) {
        return {
          ok: false,
          ready: false,
          modelLabel: 'DeepSeek（OpenCode）',
          dailyLimit: 200,
          usedToday: 0,
          remainingToday: 200,
          latestVersion: '',
          quickPrompts: DEFAULT_XIAOXING_QUICK_PROMPTS.slice(),
          error: '状态获取失败（HTTP ' + String(resp.responseCode) + '）'
        };
      }
      const rec: Record<string, Object> = JSON.parse(bodyText) as Record<string, Object>;
      const rawPrompts: Object | undefined = rec['quick_prompts'];
      const prompts: string[] = [];
      if (Array.isArray(rawPrompts)) {
        const arr: Object[] = rawPrompts as Object[];
        for (let i = 0; i < arr.length; i++) {
          if (typeof arr[i] === 'string' && (arr[i] as string).trim() !== '') {
            prompts.push((arr[i] as string).trim());
          }
        }
      }
      return {
        ok: readBool(rec, 'ok', true),
        ready: readBool(rec, 'ready', false),
        modelLabel: readStr(rec, 'model_label') || 'DeepSeek（OpenCode）',
        dailyLimit: readNum(rec, 'daily_limit', 200),
        usedToday: readNum(rec, 'used_today', 0),
        remainingToday: readNum(rec, 'remaining_today', 200),
        latestVersion: readStr(rec, 'latest_version'),
        quickPrompts: prompts.length > 0 ? prompts : DEFAULT_XIAOXING_QUICK_PROMPTS.slice(),
        error: ''
      };
    } catch (_e) {
      return {
        ok: false,
        ready: false,
        modelLabel: 'DeepSeek（OpenCode）',
        dailyLimit: 50,
        usedToday: 0,
        remainingToday: 50,
        latestVersion: '',
        quickPrompts: DEFAULT_XIAOXING_QUICK_PROMPTS.slice(),
        error: '无法连接小行云端服务，请检查网络'
      };
    } finally {
      req.destroy();
    }
  }

  static async askStream(
    question: string,
    priorMessages: XiaoXingMessage[],
    attachDiagLog: boolean,
    onMeta: (dailyLimit: number, remaining: number, latestVer: string, modelLabel: string) => void,
    onDelta: (accumulatedText: string) => void,
    onActions: (actions: XiaoXingAction[]) => void
  ): Promise<XiaoXingAskResult> {
    const cleanQuestion: string = normalizeXiaoXingQuestion(question);
    if (cleanQuestion === '') {
      return {
        ok: false,
        content: '',
        actions: [],
        dailyLimit: -1,
        remainingToday: -1,
        latestVersion: '',
        modelLabel: '',
        error: '请输入你想咨询的问题',
        code: 'EMPTY_QUESTION'
      };
    }

    const installId: string = FeedbackClient.installId();
    const payload: XiaoXingAskRequestPayload = {
      app: XIAOXING_APP_SLUG,
      install_id: installId,
      question: cleanQuestion,
      history: trimXiaoXingHistoryForRequest(priorMessages),
      context: buildClientContext(attachDiagLog),
      stream: true
    };

    const endpoint: string = XIAOXING_BASE_URL + '/api/public/assistant/ask';
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

    let sseBuf: string = '';
    let currentEvent: string = 'message';
    let receivedSse: boolean = false;
    let contentAcc: string = '';
    let actionsAcc: XiaoXingAction[] = [];
    let dailyLimit: number = -1;
    let remainingToday: number = -1;
    let latestVersion: string = '';
    let modelLabel: string = '';
    let streamError: string = '';

    const consumeText = (chunk: string): void => {
      sseBuf += chunk;
      let nl: number = sseBuf.indexOf('\n');
      while (nl >= 0) {
        const line: string = sseBuf.slice(0, nl).replace(/\r$/, '');
        sseBuf = sseBuf.slice(nl + 1);
        if (line === '') {
          currentEvent = 'message';
        } else if (line.startsWith('event:')) {
          currentEvent = line.slice(6).trim();
        } else if (line.startsWith('data:')) {
          const dataStr: string = line.slice(5).trim();
          const frame: XiaoXingSseFrame | null = parseXiaoXingSseFrame(currentEvent, dataStr);
          if (frame !== null) {
            receivedSse = true;
            if (frame.eventType === 'meta') {
              if (frame.dailyLimit >= 0) {
                dailyLimit = frame.dailyLimit;
              }
              if (frame.remainingToday >= 0) {
                remainingToday = frame.remainingToday;
              }
              if (frame.latestVersion !== '') {
                latestVersion = frame.latestVersion;
              }
              if (frame.modelLabel !== '') {
                modelLabel = frame.modelLabel;
              }
              onMeta(dailyLimit, remainingToday, latestVersion, modelLabel);
            } else if (frame.eventType === 'delta') {
              contentAcc += frame.text;
              onDelta(contentAcc);
            } else if (frame.eventType === 'actions') {
              actionsAcc = frame.actions;
              onActions(actionsAcc);
            } else if (frame.eventType === 'done') {
              if (frame.dailyLimit >= 0) {
                dailyLimit = frame.dailyLimit;
              }
              if (frame.remainingToday >= 0) {
                remainingToday = frame.remainingToday;
              }
              onMeta(dailyLimit, remainingToday, latestVersion, modelLabel);
            } else if (frame.eventType === 'error') {
              streamError = frame.error;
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
          transfer: { timeout: { connectMs: 12000, transferMs: 90000 } },
          tracing: {
            httpEventsHandler: {
              onDataReceive: (incoming: ArrayBuffer): number => {
                if (incoming.byteLength > 0) {
                  const txt: string = decoder.decodeToString(new Uint8Array(incoming), { stream: true });
                  consumeText(txt);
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
          'Content-Type': 'application/json; charset=utf-8',
          'Accept': 'text/event-stream, application/json',
          'X-Install-Id': installId
        },
        JSON.stringify(payload)
      );
      const resp: rcp.Response = await sess.fetch(req);
      const tail: string = decoder.decodeToString(new Uint8Array(0), { stream: false });
      if (tail !== '') {
        consumeText(tail);
      }
      if (sseBuf.trim() !== '') {
        consumeText('\n');
      }

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        const errBody: string = decodeUtf8(resp.body);
        const parsedErr: [string, string] = parseErrorJson(errBody, resp.statusCode);
        return {
          ok: false,
          content: '',
          actions: [],
          dailyLimit: dailyLimit,
          remainingToday: resp.statusCode === 429 ? 0 : remainingToday,
          latestVersion: latestVersion,
          modelLabel: modelLabel,
          error: parsedErr[0],
          code: parsedErr[1]
        };
      }

      if (!receivedSse) {
        const rawBody: string = decodeUtf8(resp.body);
        if (rawBody.indexOf('data:') >= 0) {
          consumeText(rawBody + '\n');
        } else if (rawBody.trim().startsWith('{')) {
          try {
            const rec: Record<string, Object> = JSON.parse(rawBody) as Record<string, Object>;
            contentAcc = readStr(rec, 'reply').trim();
            actionsAcc = parseXiaoXingActions(rec['actions']);
            dailyLimit = readNum(rec, 'daily_limit', dailyLimit);
            remainingToday = readNum(rec, 'remaining_today', remainingToday);
            latestVersion = readStr(rec, 'latest_version') || latestVersion;
            modelLabel = readStr(rec, 'model_label') || modelLabel;
            if (contentAcc !== '') {
              onDelta(contentAcc);
            }
            if (actionsAcc.length > 0) {
              onActions(actionsAcc);
            }
            onMeta(dailyLimit, remainingToday, latestVersion, modelLabel);
          } catch (_e) {
          }
        }
      }

      if (contentAcc.trim() === '' && streamError !== '') {
        return {
          ok: false,
          content: '',
          actions: [],
          dailyLimit: dailyLimit,
          remainingToday: remainingToday,
          latestVersion: latestVersion,
          modelLabel: modelLabel,
          error: streamError,
          code: 'STREAM_ERROR'
        };
      }

      return {
        ok: contentAcc.trim() !== '',
        content: contentAcc.trim(),
        actions: actionsAcc,
        dailyLimit: dailyLimit,
        remainingToday: remainingToday,
        latestVersion: latestVersion,
        modelLabel: modelLabel,
        error: contentAcc.trim() === '' ? '小行本次没有返回内容，请重试。' : '',
        code: contentAcc.trim() === '' ? 'EMPTY_REPLY' : ''
      };
    } catch (_e) {
      return {
        ok: false,
        content: contentAcc.trim(),
        actions: actionsAcc,
        dailyLimit: dailyLimit,
        remainingToday: remainingToday,
        latestVersion: latestVersion,
        modelLabel: modelLabel,
        error: '网络请求失败，请检查网络连接后重试。',
        code: 'NETWORK_ERROR'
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
}
