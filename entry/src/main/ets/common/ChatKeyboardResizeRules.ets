/**
 * 聊天/输入流页软键盘与输入栏避让通用纯几何规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 全局 KeyboardAvoidMode.RESIZE 下，键盘或表情面板抬起会收缩页面容器；
 * - ArkUI List/Scroll 以顶部为滚动锚点，收缩后不会自动把最新消息重新对齐到底部，
 *   需要按可用内容区高度是否显著收缩来判定是否重锚到底部。
 */
export const CHAT_CONTENT_RESIZE_EPSILON_VP: number = 8;

/** 计算聊天内容可视区高度（视口高度扣减底部输入栏高度）。 */
export function resolveChatContentHeight(viewportH: number, inputBarH: number): number {
  if (!Number.isFinite(viewportH) || viewportH <= 0) {
    return 0;
  }
  const safeBarH: number = Number.isFinite(inputBarH) && inputBarH > 0 ? inputBarH : 0;
  return Math.max(0, viewportH - safeBarH);
}

/**
 * 判断本次视口/输入栏几何变化是否属于内容区被压缩（键盘或表情面板上抬）：
 * 仅在内容区收缩超过阈值时返回 true；恢复变高、首次布局或非法输入均不触发强制回锚。
 */
export function shouldPinChatAfterResize(prevContentH: number, nextContentH: number): boolean {
  if (!Number.isFinite(prevContentH) || !Number.isFinite(nextContentH)) {
    return false;
  }
  const prevH: number = prevContentH > 0 ? prevContentH : 0;
  const nextH: number = nextContentH > 0 ? nextContentH : 0;
  if (prevH <= 0 || nextH <= 0) {
    return false;
  }
  return prevH - nextH >= CHAT_CONTENT_RESIZE_EPSILON_VP;
}
