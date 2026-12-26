/**
 * 软件内「问小行」纯逻辑模块（零 HarmonyOS Kit 依赖，供 ArkTS 与 Node 回归单测共用）：
 * - 白名单校验服务端返回的设置页直达路由与转反馈动作；
 * - 解析云端 /api/public/assistant/ask SSE 帧与非流式 JSON；
 * - 裁剪多轮历史上下文并格式化免费额度提示。
 */

export const XIAOXING_BASE_URL: string = 'https://desk.juo.de5.net';
export const XIAOXING_APP_SLUG: string = 'balabala';
export const XIAOXING_MAX_QUESTION_CHARS: number = 600;
export const XIAOXING_MAX_HISTORY_TURNS: number = 6;
export const XIAOXING_MAX_HISTORY_CHARS: number = 2400;

export const XIAOXING_VALID_SETTING_ROUTES: string[] = [
  'settings_appearance',
  'settings_advanced_visual',
  'settings_icon',
  'settings_desktop_widget',
  'settings_player',
  'settings_player_layout',
  'settings_danmaku',
  'settings_gesture',
  'settings_sponsor',
  'settings_home_feed',
  'settings_search',
  'settings_mine_display',
  'settings_home_filter',
  'settings_dyn_comment',
  'settings_dafeiyu',
  'settings_ai',
  'settings_asr',
  'settings_blacklist',
  'settings_webdav',
  'settings_wechat_share',
  'settings_feedback',
  'settings_simple_mode'
];

export const DEFAULT_XIAOXING_QUICK_PROMPTS: string[] = [
  '怎么关闭竖屏模式和设置下拉全屏？',
  '画中画和后台播放怎么开启？',
  '怎么屏蔽 UP 主和开启大肥鱼评论净化？',
  '播放卡顿怎么切换 CDN 线路和开启 BTR 加速？',
  '怎么导出或局域网同步我的设置？',
  '最近版本修复了哪些常见问题？'
];

export interface XiaoXingAction {
  type: string; // 'open_setting' | 'create_feedback'
  route: string;
  label: string;
  kind: string; // 'bug' | 'feature' | 'ux' | 'other'
  draft: string;
}

export interface XiaoXingMessage {
  id: string;
  role: string; // 'user' | 'assistant'
  content: string;
  createdAt: number;
  actions: XiaoXingAction[];
  errorText: string;
}

export interface XiaoXingStatusInfo {
  ok: boolean;
  ready: boolean;
  modelLabel: string;
  dailyLimit: number;
  usedToday: number;
  remainingToday: number;
  latestVersion: string;
  quickPrompts: string[];
  error: string;
}

export interface XiaoXingHistoryTurnPayload {
  role: string;
  content: string;
}

export interface XiaoXingSseFrame {
  eventType: string; // 'meta' | 'delta' | 'actions' | 'done' | 'error'
  text: string;
  actions: XiaoXingAction[];
  dailyLimit: number;
  remainingToday: number;
  latestVersion: string;
  modelLabel: string;
  error: string;
}

export interface XiaoXingRouteParam {
  initialQuestion?: string;
}

export interface FeedbackDraftRouteParam {
  draftKind?: string;
  draftBody?: string;
}

export function isValidXiaoXingSettingRoute(route: string): boolean {
  const clean: string = route.trim();
  if (clean === '') {
    return false;
  }
  for (let i = 0; i < XIAOXING_VALID_SETTING_ROUTES.length; i++) {
    if (XIAOXING_VALID_SETTING_ROUTES[i] === clean) {
      return true;
    }
  }
  return false;
}

export function normalizeFeedbackDraftKind(raw: string): string {
  const low: string = raw.trim().toLowerCase();
  if (low === 'feature' || low === 'ux' || low === 'other') {
    return low;
  }
  return 'bug';
}

function readStrField(rec: Record<string, Object>, key: string): string {
  const v: Object | undefined = rec[key];
  return typeof v === 'string' ? v : '';
}

function readNumField(rec: Record<string, Object>, key: string, fallback: number): number {
  const v: Object | undefined = rec[key];
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  return fallback;
}

export function parseXiaoXingActions(raw: Object | undefined | null): XiaoXingAction[] {
  if (raw === null || raw === undefined || !Array.isArray(raw)) {
    return [];
  }
  const out: XiaoXingAction[] = [];
  const seen: Set<string> = new Set<string>();
  const arr: Object[] = raw as Object[];
  for (let i = 0; i < arr.length; i++) {
    const item: Object = arr[i];
    if (item === null || item === undefined || typeof item !== 'object') {
      continue;
    }
    const rec: Record<string, Object> = item as Record<string, Object>;
    const t: string = readStrField(rec, 'type').trim();
    if (t === 'open_setting') {
      const route: string = readStrField(rec, 'route').trim();
      if (!isValidXiaoXingSettingRoute(route)) {
        continue;
      }
      const dedup: string = 'open_setting:' + route;
      if (seen.has(dedup)) {
        continue;
      }
      seen.add(dedup);
      const rawLabel: string = readStrField(rec, 'label').trim();
      const label: string = rawLabel !== '' ? rawLabel.slice(0, 24) : '前往对应设置';
      out.push({
        type: 'open_setting',
        route: route,
        label: label,
        kind: '',
        draft: ''
      });
    } else if (t === 'create_feedback') {
      const kind: string = normalizeFeedbackDraftKind(readStrField(rec, 'kind'));
      const dedup: string = 'create_feedback:' + kind;
      if (seen.has(dedup)) {
        continue;
      }
      seen.add(dedup);
      const rawLabel: string = readStrField(rec, 'label').trim();
      const label: string = rawLabel !== '' ? rawLabel.slice(0, 24) : '一键转为反馈工单';
      const draft: string = readStrField(rec, 'draft').trim().slice(0, 300);
      out.push({
        type: 'create_feedback',
        route: 'settings_feedback',
        label: label,
        kind: kind,
        draft: draft
      });
    }
    if (out.length >= 3) {
      break;
    }
  }
  return out;
}

export function parseXiaoXingSseFrame(eventName: string, dataJson: string): XiaoXingSseFrame | null {
  const ev: string = eventName.trim().toLowerCase();
  const raw: string = dataJson.trim();
  if (raw === '' || raw === '[DONE]') {
    return null;
  }
  let rec: Record<string, Object>;
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    if (parsed === null || parsed === undefined || typeof parsed !== 'object') {
      return null;
    }
    rec = parsed as Record<string, Object>;
  } catch (_e) {
    return null;
  }

  if (ev === 'delta') {
    const text: string = readStrField(rec, 'text');
    if (text === '') {
      return null;
    }
    return {
      eventType: 'delta',
      text: text,
      actions: [],
      dailyLimit: -1,
      remainingToday: -1,
      latestVersion: '',
      modelLabel: '',
      error: ''
    };
  }
  if (ev === 'meta') {
    return {
      eventType: 'meta',
      text: '',
      actions: [],
      dailyLimit: readNumField(rec, 'daily_limit', -1),
      remainingToday: readNumField(rec, 'remaining_today', -1),
      latestVersion: readStrField(rec, 'latest_version').trim(),
      modelLabel: readStrField(rec, 'model_label').trim(),
      error: ''
    };
  }
  if (ev === 'actions') {
    return {
      eventType: 'actions',
      text: '',
      actions: parseXiaoXingActions(rec['actions']),
      dailyLimit: -1,
      remainingToday: -1,
      latestVersion: '',
      modelLabel: '',
      error: ''
    };
  }
  if (ev === 'done') {
    return {
      eventType: 'done',
      text: '',
      actions: [],
      dailyLimit: readNumField(rec, 'daily_limit', -1),
      remainingToday: readNumField(rec, 'remaining_today', -1),
      latestVersion: '',
      modelLabel: '',
      error: ''
    };
  }
  if (ev === 'error') {
    return {
      eventType: 'error',
      text: '',
      actions: [],
      dailyLimit: -1,
      remainingToday: -1,
      latestVersion: '',
      modelLabel: '',
      error: readStrField(rec, 'error').trim() || '流式回答中断'
    };
  }
  return null;
}

export function trimXiaoXingHistoryForRequest(
  messages: XiaoXingMessage[],
  maxTurns: number = XIAOXING_MAX_HISTORY_TURNS,
  maxChars: number = XIAOXING_MAX_HISTORY_CHARS
): XiaoXingHistoryTurnPayload[] {
  const valid: XiaoXingMessage[] = [];
  for (let i = 0; i < messages.length; i++) {
    const m: XiaoXingMessage = messages[i];
    if ((m.role === 'user' || m.role === 'assistant') && m.content.trim() !== '' && m.errorText === '') {
      valid.push(m);
    }
  }
  const startIdx: number = Math.max(0, valid.length - maxTurns);
  const picked: XiaoXingHistoryTurnPayload[] = [];
  let totalChars: number = 0;
  for (let i = startIdx; i < valid.length; i++) {
    const snippet: string = valid[i].content.trim().slice(0, 600);
    if (totalChars + snippet.length > maxChars) {
      break;
    }
    totalChars += snippet.length;
    picked.push({
      role: valid[i].role,
      content: snippet
    });
  }
  return picked;
}

export function normalizeXiaoXingQuestion(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length <= XIAOXING_MAX_QUESTION_CHARS) {
    return trimmed;
  }
  return trimmed.slice(0, XIAOXING_MAX_QUESTION_CHARS);
}

export function formatXiaoXingQuotaBadge(remaining: number, limit: number, ready: boolean): string {
  if (!ready && limit <= 0) {
    return '连接中';
  }
  if (!ready) {
    return '云端维护中';
  }
  if (limit > 0 && remaining <= 0) {
    return '今日请求已达上限';
  }
  return '免费答疑 · 实时同步工单';
}

export function extractXiaoXingInitialQuestion(param: Object | null | undefined): string {
  if (param === null || param === undefined || typeof param !== 'object') {
    return '';
  }
  const p: XiaoXingRouteParam = param as XiaoXingRouteParam;
  return typeof p.initialQuestion === 'string' ? p.initialQuestion.trim().slice(0, XIAOXING_MAX_QUESTION_CHARS) : '';
}

export function extractFeedbackDraftKind(param: Object | null | undefined): string {
  if (param === null || param === undefined || typeof param !== 'object') {
    return '';
  }
  const p: FeedbackDraftRouteParam = param as FeedbackDraftRouteParam;
  return typeof p.draftKind === 'string' ? p.draftKind.trim() : '';
}

export function extractFeedbackDraftBody(param: Object | null | undefined): string {
  if (param === null || param === undefined || typeof param !== 'object') {
    return '';
  }
  const p: FeedbackDraftRouteParam = param as FeedbackDraftRouteParam;
  return typeof p.draftBody === 'string' ? p.draftBody.trim() : '';
}
