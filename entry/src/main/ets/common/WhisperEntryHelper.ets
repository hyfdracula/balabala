import { Haptics } from './Haptics';
import { pushFreshWhisperChatRoute } from './NavRouteHelper';
import { Toast } from './Toast';
import {
  evaluateWhisperEntry,
  WhisperEntryDecision,
  WhisperTargetInput
} from './WhisperEntryRules';
import { BiliHttp } from '../core/net/BiliHttp';

/**
 * 全站统一主动发起私信导航封装：
 * - 统一执行登录态、目标 UID 合法性与禁止给自己发私信校验；
 * - 强制以 `LaunchMode.NEW_INSTANCE` 压入 `whisper_chat`，彻底规避同名页面复用导致旧聊天记录串页。
 */
export function openWhisperChatWithGuard(stack: NavPathStack, input: WhisperTargetInput): boolean {
  const decision: WhisperEntryDecision = evaluateWhisperEntry(
    input,
    BiliHttp.hasLoginCookie(),
    BiliHttp.cookieMid()
  );
  if (!decision.allowed || decision.param === null) {
    if (decision.toastMessage !== '') {
      Toast.info(decision.toastMessage);
    }
    return false;
  }
  Haptics.tap();
  pushFreshWhisperChatRoute(stack, decision.param);
  return true;
}
