import {
  COMMENT_SPACING_COMPACT,
  COMMENT_SPACING_RELAXED,
  COMMENT_SPACING_TIGHT,
  CommentCardSpacingMode,
  normalizeCommentCardSpacing
} from './CommentSpacingPolicy';

/**
 * 评论区与楼中楼/对话链「展开全文 / 收起」整行热区策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 将原本仅覆盖左侧文字宽度（约 23~46vp）的裸 Text 切换升级为占满正文列宽（width 100%）的整行可点击热区，
 *   兼顾直板机单手右手拇指操作与平板/折叠屏右侧分栏（右栏靠右点击）高频交互；
 * - 统一收口全站 8 端 12 处挂载点（播放页主评/楼中楼/对话链、Story 主评热度与时间/楼中楼/对话链、
 *   动态详情主评/楼中楼、专栏主评/楼中楼、动态列表快捷评论、消息回复）的文案、无障碍播报、
 *   全局唯一语义 `.id(...)`、四档评论间距自适应最小高度与防手势误触门控。
 */

export type CommentExpandToggleScope =
  'player_main'
  | 'player_sub'
  | 'player_dlg'
  | 'story_main'
  | 'story_main_time'
  | 'story_sub'
  | 'story_dlg'
  | 'dyn_main'
  | 'dyn_sub'
  | 'article_main'
  | 'article_sub'
  | 'dyntab_main'
  | 'msg_sub';

export const COMMENT_EXPAND_LABEL: string = '展开全文';
export const COMMENT_COLLAPSE_LABEL: string = '收起';

export const COMMENT_EXPAND_A11Y_LABEL: string = '展开评论全文';
export const COMMENT_COLLAPSE_A11Y_LABEL: string = '收起评论全文';

export const COMMENT_EXPAND_TOGGLE_FONT_SIZE_VP: number = 11.5;
export const COMMENT_EXPAND_TOGGLE_RADIUS_VP: number = 4;
export const COMMENT_EXPAND_TOGGLE_CLICK_SCALE: number = 0.985;
export const COMMENT_EXPAND_TOGGLE_SAFE_MIN_HEIGHT_VP: number = 24;

export interface CommentExpandToggleMetrics {
  /** 是否占满正文列整行宽度（始终为 true） */
  fullWidth: boolean;
  /** 整行最小触控高度（vp），随四档评论间距微调且始终不低于 24vp */
  minHeight: number;
  /** 整行上下内边距（vp） */
  padV: number;
}

/** 结算「展开全文 / 收起」按钮展示文案。 */
export function resolveCommentExpandToggleLabel(expanded: boolean): string {
  return expanded ? COMMENT_COLLAPSE_LABEL : COMMENT_EXPAND_LABEL;
}

/** 结算「展开全文 / 收起」整行无障碍语义文案。 */
export function resolveCommentExpandToggleA11y(expanded: boolean): string {
  return expanded ? COMMENT_COLLAPSE_A11Y_LABEL : COMMENT_EXPAND_A11Y_LABEL;
}

/**
 * 结算全局唯一语义 `.id(...)`：
 * - 严格按宿主场景前缀区分（含 Story 热度/时间双页签并发挂载区分），避免跨页面/跨页签重复 ID。
 */
export function buildCommentExpandToggleId(scope: CommentExpandToggleScope, rpid: string): string {
  const safeRpid: string = typeof rpid === 'string' ? rpid.trim() : '';
  if (safeRpid === '') {
    return '';
  }
  if (scope === 'player_main') {
    return 'player_comment_expand_btn_' + safeRpid;
  }
  if (scope === 'player_sub') {
    return 'player_sub_expand_btn_' + safeRpid;
  }
  if (scope === 'player_dlg') {
    return 'player_dlg_expand_btn_' + safeRpid;
  }
  if (scope === 'story_main') {
    return 'story_comment_expand_btn_' + safeRpid;
  }
  if (scope === 'story_main_time') {
    return 'story_comment_expand_btn_time_' + safeRpid;
  }
  if (scope === 'story_sub') {
    return 'story_sub_expand_btn_' + safeRpid;
  }
  if (scope === 'story_dlg') {
    return 'story_dlg_expand_btn_' + safeRpid;
  }
  if (scope === 'dyn_main') {
    return 'dyn_comment_expand_btn_' + safeRpid;
  }
  if (scope === 'dyn_sub') {
    return 'dyn_sub_expand_btn_' + safeRpid;
  }
  if (scope === 'article_main') {
    return 'article_comment_fold_btn_' + safeRpid;
  }
  if (scope === 'article_sub') {
    return 'article_sub_comment_fold_btn_' + safeRpid;
  }
  if (scope === 'dyntab_main') {
    return 'dyntab_comment_fold_btn_' + safeRpid;
  }
  return 'msg_sub_comment_fold_btn_' + safeRpid;
}

/**
 * 按四档评论卡片间距档位结算整行「展开全文 / 收起」几何热区：
 * - 始终保持 `fullWidth: true`（正文列 100% 整行可点）；
 * - 极紧凑/紧凑档同步收紧上下留白不撑高卡片，宽松档适度放宽热区高度，且全档位守住 >= 24vp 垂直热区底线。
 */
export function resolveCommentExpandToggleMetrics(
  rawSpacingMode: string | undefined | null,
  compact: boolean = false
): CommentExpandToggleMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawSpacingMode);
  let minH: number = 26;
  let padV: number = 4;
  if (mode === COMMENT_SPACING_TIGHT) {
    minH = 24;
    padV = 3;
  } else if (mode === COMMENT_SPACING_COMPACT) {
    minH = 25;
    padV = 3.5;
  } else if (mode === COMMENT_SPACING_RELAXED) {
    minH = 28;
    padV = 5;
  }
  return {
    fullWidth: true,
    minHeight: compact ? Math.max(COMMENT_EXPAND_TOGGLE_SAFE_MIN_HEIGHT_VP, minH - 1) : minH,
    padV: padV
  };
}

/**
 * 判断本次点击整行「展开全文 / 收起」是否应当执行状态切换：
 * - 若当前处于 Story 评论区横滑切页冷却窗口，或刚触发整条长按复制/自由选字取消防穿透窗口，则拦截本次点击，
 *   防止扩大热区后误触展开/收起。
 */
export function shouldTriggerCommentExpandToggle(
  swipeBlocked: boolean,
  tapGuardBlocked: boolean
): boolean {
  return !swipeBlocked && !tapGuardBlocked;
}
