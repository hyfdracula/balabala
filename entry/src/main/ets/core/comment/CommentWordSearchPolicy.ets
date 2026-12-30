/**
 * 评论区关键词点击直接搜索纯逻辑策略模块（零外部导入 / 零 HarmonyOS SDK 依赖）：
 * - 独立于 `CommentLinkHelper`（后者依赖 `BiliEmoteApi -> BiliHttp -> PrefsStore`），
 *   彻底杜绝 `PrefsStore` 静态初始化期循环导入导致 `COMMENT_WORD_SEARCH_DEFAULT` 退化为 `undefined` 的隐性陷阱；
 * - 统一收口默认值（默认开启，对齐官方体验）、归一化与设置页动态说明/轻提示文案。
 */

export const COMMENT_WORD_SEARCH_DEFAULT: boolean = true;

export function normalizeCommentWordSearch(raw: boolean | undefined | null): boolean {
  return typeof raw === 'boolean' ? raw : COMMENT_WORD_SEARCH_DEFAULT;
}

export function commentWordSearchSubtitle(enabled: boolean): string {
  return enabled
    ? '评论区高亮关键词附带搜索图标，点击直接发起站内搜索（与官方客户端体验一致）'
    : '已关闭，评论区搜索关键词按普通文字显示，不展示高亮与搜索图标';
}

export function commentWordSearchToastFeedback(enabled: boolean): string {
  return enabled ? '已开启评论区关键词点击搜索' : '已关闭评论区关键词点击搜索';
}
