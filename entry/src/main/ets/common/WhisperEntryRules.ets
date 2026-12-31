import { WhisperChatRouteParam, WhisperMessageItem } from './Types';

/**
 * 主动发起私信入口与新会话冷启纯规则（零 HarmonyOS SDK 依赖，可直接在 Node 回归单测执行）：
 * - 统一收口各用户主页/卡片/关系列表的「发私信」按钮显隐条件与点击鉴权裁决（登录态 / UID 合法性 / 禁止给自己发私信）；
 * - 规范化 `WhisperChatRouteParam` 路由参数与会话标题展示；
 * - 约束空会话已读回执门禁（避免新开空会话误写无 `seqno` 的 90s 未读压制窗口）；
 * - 处理首次建会话发送后的本地乐观消息合并去重（规避 B 站写后即读短延迟导致刚发首条消息闪烁消失）。
 */

export interface WhisperTargetInput {
  mid: number;
  uname: string;
  face: string;
  sessionType?: number;
  maxSeqno?: string;
}

export type WhisperEntryBlockReason = 'none' | 'not_logged_in' | 'invalid_mid' | 'self';

export interface WhisperEntryDecision {
  allowed: boolean;
  reason: WhisperEntryBlockReason;
  toastMessage: string;
  param: WhisperChatRouteParam | null;
}

export const WHISPER_LOGIN_REQUIRED_TOAST: string = '请先登录 B 站账号';
export const WHISPER_INVALID_TARGET_TOAST: string = '该用户信息无效，暂无法发起私信';
export const WHISPER_SELF_FORBIDDEN_TOAST: string = '不能给自己发送私信';

function normalizePositiveMid(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0) {
    return 0;
  }
  return Math.floor(raw);
}

function normalizeSessionType(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw) || raw <= 0) {
    return 1;
  }
  return Math.floor(raw);
}

/**
 * 判定指定用户卡片 / 主页是否应展示「私信 / 发私信」入口按钮：
 * - 目标 UID 必须为正整数；
 * - 仅在明确确认目标为用户本人（`selfMid > 0 && targetMid === selfMid`）时隐藏；
 * - 未登录态（`selfMid <= 0`）仍保留入口展示，点击后由 `evaluateWhisperEntry` 给出明确登录提示，与「+ 关注」交互保持一致。
 */
export function canShowWhisperEntry(targetMid: number, selfMid: number): boolean {
  const cleanTarget: number = normalizePositiveMid(targetMid);
  if (cleanTarget <= 0) {
    return false;
  }
  const cleanSelf: number = normalizePositiveMid(selfMid);
  if (cleanSelf > 0 && cleanTarget === cleanSelf) {
    return false;
  }
  return true;
}

/**
 * 裁决一次主动打开私信聊天页的请求，并构造规范化 `WhisperChatRouteParam`：
 * - 严格校验登录态、目标 ID 与单聊禁自发（`sessionType === 1 && targetMid === selfMid`）；
 * - 群聊/粉丝团等非单聊会话（`sessionType !== 1`）不误触发本人 UID 拦截。
 */
export function evaluateWhisperEntry(
  input: WhisperTargetInput,
  hasLoginCookie: boolean,
  selfMid: number
): WhisperEntryDecision {
  if (!hasLoginCookie) {
    return {
      allowed: false,
      reason: 'not_logged_in',
      toastMessage: WHISPER_LOGIN_REQUIRED_TOAST,
      param: null
    };
  }
  const cleanMid: number = normalizePositiveMid(input.mid);
  if (cleanMid <= 0) {
    return {
      allowed: false,
      reason: 'invalid_mid',
      toastMessage: WHISPER_INVALID_TARGET_TOAST,
      param: null
    };
  }
  const sType: number = normalizeSessionType(input.sessionType);
  const cleanSelf: number = normalizePositiveMid(selfMid);
  if (sType === 1 && cleanSelf > 0 && cleanMid === cleanSelf) {
    return {
      allowed: false,
      reason: 'self',
      toastMessage: WHISPER_SELF_FORBIDDEN_TOAST,
      param: null
    };
  }
  const cleanMaxSeq: string = (input.maxSeqno ?? '').trim();
  const param: WhisperChatRouteParam = {
    talkerId: cleanMid,
    uname: input.uname.trim(),
    face: input.face.trim(),
    sessionType: sType,
    maxSeqno: cleanMaxSeq !== '' && cleanMaxSeq !== '0' ? cleanMaxSeq : ''
  };
  return {
    allowed: true,
    reason: 'none',
    toastMessage: '',
    param: param
  };
}

/**
 * 判定当前私信会话是否应当上报已读回执与本地防回弹清除记录：
 * - 仅当服务端返回或路由透传了有效非零 `seqno` 时执行；
 * - 严禁对尚未产生任何云端消息的全新空会话写入空 `seqno` 清除记录，防止触发 90s 盲压制窗口吞掉对方随后发来的首条回复。
 */
export function shouldAckWhisperSession(bestSeqno: string, messageCount: number): boolean {
  const cleanSeq: string = bestSeqno.trim();
  if (cleanSeq !== '' && cleanSeq !== '0') {
    return true;
  }
  return Number.isFinite(messageCount) && messageCount > 0;
}

/** 构造发送成功后的本地确认消息条目，确保新开会话首条消息立即可见不闪失 */
export function buildOptimisticWhisperMessage(
  msgKey: string,
  senderUid: number,
  receiverId: number,
  content: string,
  timestampSec: number
): WhisperMessageItem {
  const cleanKey: string = msgKey.trim();
  const ts: number = Number.isFinite(timestampSec) && timestampSec > 0
    ? Math.floor(timestampSec)
    : Math.floor(Date.now() / 1000);
  const cleanSender: number = normalizePositiveMid(senderUid);
  const cleanReceiver: number = normalizePositiveMid(receiverId);
  return {
    msgKey: cleanKey !== '' ? cleanKey : ('local_' + String(cleanSender) + '_' + String(ts)),
    senderUid: cleanSender,
    receiverId: cleanReceiver,
    content: content.trim(),
    timestamp: ts,
    msgType: 1,
    recalled: false
  };
}

function isLocalSentAlreadyOnServer(localItem: WhisperMessageItem, serverItems: WhisperMessageItem[]): boolean {
  const localKey: string = localItem.msgKey.trim();
  const hasRealServerKey: boolean = localKey !== '' && !localKey.startsWith('local_');
  const localContent: string = localItem.content.trim();
  for (let i = 0; i < serverItems.length; i++) {
    const s: WhisperMessageItem = serverItems[i];
    if (hasRealServerKey && s.msgKey.trim() === localKey) {
      return true;
    }
    if (s.senderUid === localItem.senderUid &&
      !s.recalled &&
      s.content.trim() === localContent &&
      Math.abs(s.timestamp - localItem.timestamp) <= 120) {
      return true;
    }
  }
  return false;
}

/**
 * 将服务端拉取的私信列表与短窗口内的本地已发送确认消息合并去重：
 * - 若服务端已包含同 `msgKey`（含已撤回态）或 120s 内同发送者同文本消息，以服务端记录为准；
 * - 否则保留本地已确认消息，消除全新会话首次发信因主从同步延迟导致的短暂空列表闪屏；
 * - 同时返回仍需保留的未落盘本地缓冲，超过 120s 自动过期清理。
 */
export interface WhisperLocalMergeResult {
  merged: WhisperMessageItem[];
  remainingLocal: WhisperMessageItem[];
}

export function mergeWhisperMessagesWithLocalSent(
  serverItems: WhisperMessageItem[],
  localSent: WhisperMessageItem[],
  nowSec: number
): WhisperLocalMergeResult {
  const merged: WhisperMessageItem[] = serverItems.slice();
  const remainingLocal: WhisperMessageItem[] = [];
  if (localSent.length === 0) {
    return { merged: merged, remainingLocal: remainingLocal };
  }
  const safeNow: number = Number.isFinite(nowSec) && nowSec > 0 ? Math.floor(nowSec) : Math.floor(Date.now() / 1000);
  for (let i = 0; i < localSent.length; i++) {
    const loc: WhisperMessageItem = localSent[i];
    if (isLocalSentAlreadyOnServer(loc, serverItems)) {
      continue;
    }
    if ((safeNow - loc.timestamp) > 120) {
      continue;
    }
    remainingLocal.push(loc);
    merged.push(loc);
  }
  return { merged: merged, remainingLocal: remainingLocal };
}

/** 解析私信聊天页顶部标题（优先采用带本地备注的展示名，缺失时降级为「用户 UID」） */
export function resolveWhisperChatDisplayTitle(
  talkerId: number,
  rawUname: string,
  formattedRemarkName: string
): string {
  const formatted: string = formattedRemarkName.trim();
  if (formatted !== '') {
    return formatted;
  }
  const raw: string = rawUname.trim();
  if (raw !== '') {
    return raw;
  }
  const cleanId: number = normalizePositiveMid(talkerId);
  return cleanId > 0 ? ('用户 ' + String(cleanId)) : '私信聊天';
}

/** 判定私信聊天页是否允许从顶栏一键直达对方 UP 主个人空间（仅普通单聊用户会话允许） */
export function canOpenWhisperTalkerSpace(talkerId: number, sessionType: number): boolean {
  return normalizePositiveMid(talkerId) > 0 && normalizeSessionType(sessionType) === 1;
}
