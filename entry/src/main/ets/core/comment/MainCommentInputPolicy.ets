/**
 * 主评论区发评入口展示策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 秒级单测）：
 * - 对齐楼中楼 `SubReplyInputPolicy.ets` 与 B 站官方 / Story 竖屏评论区交互：
 *   1. 默认采用 `bar`（底部常驻发评栏）：在评论列表下方独立排布紧凑发评入口条（触发胶囊 + 表情 + 图片快捷入口），
 *      与评论列表在垂直布局流中严格分离，彻底消除右下角悬浮圆钮在视频展开态、收起态与滚动过程中对评论正文/楼中楼摘要的任何遮挡；
 *   2. 提供 `fab`（悬浮圆形按钮·经典）：保留既有右下/左下角悬浮圆形发评论按钮（完整兼容智感握持左手镜像、
 *      沉浸光感原生 Tabs 折射及「评论区发送按钮沉浸光感」），满足老用户交互偏好；
 * - 矮屏/紧凑高度（如小折叠外屏、横屏全屏侧边评论栏）继续自动收敛至顶部排序栏「写评论」芯片，不挤占垂直空间；
 * - 直播间或已关闭评论区时一律隐藏所有发评入口。
 */

export type MainCommentInputMode = 'bar' | 'fab';

export const MAIN_COMMENT_INPUT_BAR: MainCommentInputMode = 'bar';
export const MAIN_COMMENT_INPUT_FAB: MainCommentInputMode = 'fab';
export const MAIN_COMMENT_INPUT_DEFAULT: MainCommentInputMode = MAIN_COMMENT_INPUT_BAR;

export interface MainCommentInputOptionSpec {
  id: MainCommentInputMode;
  label: string;
  shortLabel: string;
  desc: string;
}

export const MAIN_COMMENT_INPUT_OPTIONS: MainCommentInputOptionSpec[] = [
  {
    id: MAIN_COMMENT_INPUT_BAR,
    label: '底部常驻发评栏（默认）',
    shortLabel: '底部常驻',
    desc: '在评论列表下方独立排布紧凑发评入口，彻底避免遮挡评论正文与回复文字（矮屏自动收纳至排序栏）'
  },
  {
    id: MAIN_COMMENT_INPUT_FAB,
    label: '悬浮圆形按钮（经典）',
    shortLabel: '悬浮按钮',
    desc: '保留右下角（左手握持左下角）悬浮圆形写评论按钮，释放纵向空间并支持原生液态玻璃折射'
  }
];

/** 归一化持久化或外部传入的主评论发评入口样式，缺省或非法值回退 `bar`。 */
export function normalizeMainCommentInputMode(raw: string | undefined | null): MainCommentInputMode {
  if (raw === MAIN_COMMENT_INPUT_FAB) {
    return MAIN_COMMENT_INPUT_FAB;
  }
  return MAIN_COMMENT_INPUT_BAR;
}

/** 是否启用经典悬浮圆形按钮模式。 */
export function isMainCommentFabMode(raw: string | undefined | null): boolean {
  return normalizeMainCommentInputMode(raw) === MAIN_COMMENT_INPUT_FAB;
}

/** 设置行右侧展示的简短状态标签。 */
export function mainCommentInputModeShortLabel(raw: string | undefined | null): string {
  const mode: MainCommentInputMode = normalizeMainCommentInputMode(raw);
  for (let i = 0; i < MAIN_COMMENT_INPUT_OPTIONS.length; i++) {
    if (MAIN_COMMENT_INPUT_OPTIONS[i].id === mode) {
      return MAIN_COMMENT_INPUT_OPTIONS[i].shortLabel;
    }
  }
  return '底部常驻';
}

/** 设置弹窗用的完整样式标题。 */
export function mainCommentInputModeLabel(raw: string | undefined | null): string {
  const mode: MainCommentInputMode = normalizeMainCommentInputMode(raw);
  for (let i = 0; i < MAIN_COMMENT_INPUT_OPTIONS.length; i++) {
    if (MAIN_COMMENT_INPUT_OPTIONS[i].id === mode) {
      return MAIN_COMMENT_INPUT_OPTIONS[i].label;
    }
  }
  return '底部常驻发评栏（默认）';
}

/** 设置行副标题：随当前模式说明差异与作用范围。 */
export function mainCommentInputModeSubtitle(raw: string | undefined | null): string {
  if (isMainCommentFabMode(raw)) {
    return '当前：角落悬浮圆形按钮写评论（经典）；可切回底部常驻发评栏彻底避免遮挡评论文字（覆及视频、动态与专栏评论区）';
  }
  return '当前：评论列表底部常驻紧凑发评栏，零遮挡评论文字；可切换回经典悬浮圆形按钮（覆及视频、动态与专栏评论区）';
}

/** 切换主评论发评入口样式时的即时轻提示文案。 */
export function mainCommentInputModeToastFeedback(raw: string | undefined | null): string {
  if (isMainCommentFabMode(raw)) {
    return '已切换为经典悬浮圆形写评论按钮';
  }
  return '已切换为评论区底部常驻发评栏（无遮挡）';
}

/** 播放页主评论区是否显示底部常驻发评触发栏（`bar` 模式、非直播、评论未关闭且非紧凑矮屏）。 */
export function shouldShowPlayerCommentBottomBar(
  rawMode: string | undefined | null,
  isLive: boolean,
  commentClosed: boolean,
  compactPanelHeight: boolean
): boolean {
  return !isMainCommentFabMode(rawMode) && !isLive && !commentClosed && !compactPanelHeight;
}

/** 播放页主评论区是否允许挂载悬浮写评论圆钮（仅 `fab` 模式、评论页可见、非直播、评论未关闭且非紧凑矮屏）。 */
export function shouldShowPlayerCommentComposeFab(
  rawMode: string | undefined | null,
  commentsVisible: boolean,
  isLive: boolean,
  commentClosed: boolean,
  compactPanelHeight: boolean
): boolean {
  return isMainCommentFabMode(rawMode) && commentsVisible && !isLive && !commentClosed && !compactPanelHeight;
}

/**
 * 计算播放页评论列表末尾页脚 `ListItem` 高度（vp）：
 * - 紧凑矮屏：保持最小安全底边距（写评论按钮在顶部排序栏）；
 * - 底部常驻发评栏（`bar`）：底部发评栏已在 `List` 外独占高度并吸收 `bottomInset`，末尾仅保留清爽页脚，无冗余 86vp 留白；
 * - 悬浮圆钮（`fab`）：保持原有 `bottomInset + 86 / 64` 避让区，确保滚到底部时末条评论完整越过悬浮圆钮。
 */
export function resolvePlayerCommentFooterHeightVp(
  rawMode: string | undefined | null,
  isCompactHeight: boolean,
  isShortPanel: boolean,
  bottomInset: number = 0
): number {
  const safeInset: number = Number.isFinite(bottomInset) && bottomInset > 0 ? Math.round(bottomInset) : 0;
  if (isCompactHeight) {
    return Math.max(16, safeInset + 12);
  }
  if (!isMainCommentFabMode(rawMode)) {
    return isShortPanel ? 32 : 40;
  }
  return isShortPanel ? (safeInset + 64) : (safeInset + 86);
}

/**
 * 计算播放页底部常驻发评栏在 120Hz 纯 GPU 视频收起/竖屏展开合成期间的垂直补偿位移（vp）：
 * - 静息态（未合成）：`fabTranslateY === 0 && panelContentTranslateY === 0`，返回 `0`；
 * - 合成态：外层面板下移 `panelShiftY`（`fabTranslateY = -panelShiftY`）且内容容器附加 `panelContentTranslateY`，
 *   发评栏叠加 `fabTranslateY - panelContentTranslateY` 可严丝合缝贴合屏幕可见底边，提交落位零跳变。
 */
export function resolvePlayerCommentBarTranslateY(
  fabTranslateY: number,
  panelContentTranslateY: number
): number {
  const safeFabTy: number = Number.isFinite(fabTranslateY) ? fabTranslateY : 0;
  const safeContentTy: number = Number.isFinite(panelContentTranslateY) ? panelContentTranslateY : 0;
  const total: number = safeFabTy - safeContentTy;
  return Math.abs(total) < 0.01 ? 0 : total;
}

/** 兄弟详情页（动态详情 / 专栏详情）是否显示底部常驻发评栏。 */
export function shouldShowDetailCommentBottomBar(
  rawMode: string | undefined | null,
  hasCommentTarget: boolean,
  commentClosed: boolean
): boolean {
  return !isMainCommentFabMode(rawMode) && hasCommentTarget && !commentClosed;
}

/** 兄弟详情页（动态详情 / 专栏详情）是否显示经典悬浮写评论圆钮。 */
export function shouldShowDetailCommentFab(
  rawMode: string | undefined | null,
  hasCommentTarget: boolean,
  commentClosed: boolean
): boolean {
  return isMainCommentFabMode(rawMode) && hasCommentTarget && !commentClosed;
}

/** 计算兄弟详情页（动态/专栏）主评论列表末尾空白高度（vp）。 */
export function resolveDetailCommentFooterBlankVp(
  rawMode: string | undefined | null,
  hasCommentTarget: boolean,
  commentClosed: boolean,
  bottomInset: number = 0
): number {
  const safeInset: number = Number.isFinite(bottomInset) && bottomInset > 0 ? Math.round(bottomInset) : 0;
  if (!hasCommentTarget || commentClosed) {
    return safeInset + 20;
  }
  if (!isMainCommentFabMode(rawMode)) {
    return 16;
  }
  return safeInset + 86;
}

/** 主评论草稿或已选配图是否存在未发送内容。 */
export function hasMainCommentPendingDraft(draft: string, picCount: number): boolean {
  const hasText: boolean = typeof draft === 'string' && draft.trim().length > 0;
  const hasPics: boolean = Number.isFinite(picCount) && picCount > 0;
  return hasText || hasPics;
}

/** 计算底部发评触发栏胶囊内展示的引导文案或草稿摘要（单行截断防忘发）。 */
export function resolveMainCommentTriggerText(draft: string, picCount: number): string {
  const trimmed: string = typeof draft === 'string' ? draft.trim().replace(/\s+/g, ' ') : '';
  if (trimmed !== '') {
    return '[草稿] ' + trimmed;
  }
  const safePics: number = Number.isFinite(picCount) && picCount > 0 ? Math.floor(picCount) : 0;
  if (safePics > 0) {
    return '已选 ' + String(safePics) + ' 张配图，点击继续发表评论...';
  }
  return '发一条友善的评论...';
}
