/**
 * 私信聊天页键盘避让几何规则（复用全站聊天输入流公共规则）：
 * WhisperChatPage 在可视内容区高度收缩时把消息列表重新锚定到底部。
 */
import {
  CHAT_CONTENT_RESIZE_EPSILON_VP,
  resolveChatContentHeight,
  shouldPinChatAfterResize
} from '../../common/ChatKeyboardResizeRules';

export const WHISPER_CHAT_CONTENT_RESIZE_EPSILON_VP: number = CHAT_CONTENT_RESIZE_EPSILON_VP;

/** 计算消息列表实际可视内容区高度（视口高度扣减底部输入栏高度）。 */
export function resolveWhisperChatContentHeight(viewportH: number, inputBarH: number): number {
  return resolveChatContentHeight(viewportH, inputBarH);
}

/** 判断本次视口/输入栏几何变化是否属于内容区被压缩，需要重锚到底部。 */
export function shouldPinWhisperChatAfterResize(prevContentH: number, nextContentH: number): boolean {
  return shouldPinChatAfterResize(prevContentH, nextContentH);
}
