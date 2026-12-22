/**
 * 评论详情（楼中楼）顶部楼主原评论展示策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 默认开启（`true`）：点击任意评论进入评论详情/楼中楼时，顶部直接完整展示已展开的楼主原评论
 *   （`SubReplyRootBlock` 不受外层 `commentFoldLines` 折叠行数截断），减少长评论退回再点「展开全文」的来回跳转；
 * - 兼容新旧体验并存：用户仍可在「设置 → 动态与评论 → 评论详情显示楼主原评论」随时关闭，恢复紧凑回复列表并在顶栏保留「赞楼主」按钮；
 * - 通知跳转定位（`forceShowRoot = true`）与消息快捷回复页始终展示楼主原评论，不受关闭开关影响；
 * - 统一仲裁「是否渲染楼主块 / 顶栏赞楼主胶囊 / 全屏 Loading 遮罩 / 全屏空态 / 列表顶距」，避免网络加载或切换排序时先闪白/隐藏已持有的楼主评论。
 */

export const SUB_REPLY_SHOW_ROOT_DEFAULT: boolean = true;

/** 一次性升级迁移标记：将历史上默认关闭（false）的旧用户配置温和迁至新默认开启（true），之后永久尊重用户手动切换。 */
export const SUB_REPLY_SHOW_ROOT_MIGRATION_KEY: string = 'migrated_sub_reply_show_root_v1';

export interface SubReplyRootMigrationResult {
  nextValue: boolean;
  needPersist: boolean;
}

/** 是否在评论详情列表顶部展示已展开的楼主原评论块（`SubReplyRootBlock`）。 */
export function shouldShowSubReplyRoot(
  hasRoot: boolean,
  forceShowRoot: boolean,
  showRootSetting: boolean
): boolean {
  return hasRoot && (forceShowRoot || showRootSetting);
}

/**
 * 是否在评论详情顶栏右侧显示「赞楼主」快捷胶囊：
 * - 仅在未打开「查看对话」且顶部未展示楼主原评论块时展示，避免与 `SubReplyRootBlock` 内置点赞按钮重复，
 *   同时确保关闭顶部楼主展示的老习惯用户仍可直接给楼主点赞。
 */
export function shouldShowSubReplyHeaderLikePill(
  hasRoot: boolean,
  subDialogOpen: boolean,
  forceShowRoot: boolean,
  showRootSetting: boolean
): boolean {
  return hasRoot && !subDialogOpen && !shouldShowSubReplyRoot(hasRoot, forceShowRoot, showRootSetting);
}

/**
 * 是否以全区域居中的 Loading 占位替代整个列表：
 * - 仅当列表顶部**不展示**楼主原评论块且当前暂无子回复时才全区域居中转圈；
 * - 当顶部需要展示楼主原评论块时，直接渲染列表（首项为已展开的楼主原评论，其下方紧跟内联加载项），
 *   做到点击评论 0ms 即可阅读楼主完整内容，且切换楼中楼排序时楼主块不再闪烁消失。
 */
export function shouldShowSubReplyFullLoading(
  subLoading: boolean,
  subRepliesCount: number,
  hasRoot: boolean,
  forceShowRoot: boolean,
  showRootSetting: boolean
): boolean {
  return subLoading && subRepliesCount === 0 && !shouldShowSubReplyRoot(hasRoot, forceShowRoot, showRootSetting);
}

/**
 * 是否以全区域居中的空态占位替代整个列表：
 * - 仅当不展示楼主原评论块且回复数为 0 时使用全区域空态；
 * - 当顶部展示楼主原评论块时，保留列表并在楼主块隔断槽下方显示空回复提示。
 */
export function shouldShowSubReplyFullEmpty(
  subLoading: boolean,
  subRepliesCount: number,
  hasRoot: boolean,
  forceShowRoot: boolean,
  showRootSetting: boolean
): boolean {
  return !subLoading && subRepliesCount === 0 && !shouldShowSubReplyRoot(hasRoot, forceShowRoot, showRootSetting);
}

/**
 * 计算楼中楼列表顶部留白：
 * - 展示楼主原评论块时顶距为 0（由 `SubReplyRootBlock` 自身内边距负责呼吸感）；
 * - 隐藏楼主原评论块时保留紧凑/常规顶距，避免首条回复紧贴排序栏底线。
 */
export function resolveSubReplyListTopPadVp(
  hasRoot: boolean,
  forceShowRoot: boolean,
  showRootSetting: boolean,
  compact: boolean = false
): number {
  if (shouldShowSubReplyRoot(hasRoot, forceShowRoot, showRootSetting)) {
    return 0;
  }
  return compact ? 6 : 10;
}

/**
 * 旧版本升级一次性迁移决策：
 * - `isOverride === true`（例如导入备份 / 预览 JSON）或已迁移过时，原样保留 `currentValue`，绝不覆盖用户手动关闭的偏好；
 * - 首次从历史默认关闭版本升级上来时，一次性迁移为 `true` 并要求落盘写入迁移标记。
 */
export function resolveSubReplyRootMigration(
  currentValue: boolean,
  isOverride: boolean,
  alreadyMigrated: boolean
): SubReplyRootMigrationResult {
  if (isOverride || alreadyMigrated) {
    return { nextValue: currentValue, needPersist: false };
  }
  return { nextValue: SUB_REPLY_SHOW_ROOT_DEFAULT, needPersist: true };
}

/** 设置页「评论详情显示楼主原评论」开关动态副标题。 */
export function subReplyShowRootSubtitle(showRoot: boolean): string {
  if (showRoot) {
    return '当前：点开评论详情时顶部直接展示已展开的楼主原评论（默认），长评论无需返回再展开查看';
  }
  return '当前：已隐藏顶部楼主原评论，仅展示回复列表并在顶栏保留「赞楼主」快捷按钮';
}

/** 切换开关时的即时轻提示文案。 */
export function subReplyShowRootToastFeedback(showRoot: boolean): string {
  if (showRoot) {
    return '已开启：评论详情顶部直接展示已展开的楼主原评论';
  }
  return '已关闭：评论详情隐藏顶部楼主原评论';
}
