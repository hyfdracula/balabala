/**
 * 播放页详情区「视频章节」默认收起与就地展开纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认 `playerIntroCollapseChapters = true` 将简介页视频章节收起为单行摘要入口，释放首屏纵向空间（节省缩略图列表 ~108vp 占位），
 *   用户轻点即可就地展开章节卡片并自动定位到当前播放章节，同时消除未展开时内层横向 List 对左滑切评论区的潜在竞争；
 * - 严格遵守新旧体验并存原则：支持在标准/简洁播放设置页一键关闭恢复直接展开，并在应用内小窗最大化恢复时保留当次手动展开/收起态。
 */

export const PLAYER_INTRO_COLLAPSE_CHAPTERS_DEFAULT: boolean = true;

/** 计算进入视频详情页时「视频章节」区域的初始展开态（默认收起开启时初始折叠） */
export function resolveInitialIntroChaptersExpanded(collapseByDefault: boolean): boolean {
  return !collapseByDefault;
}

/**
 * 结算应用内小窗最大化恢复后的「视频章节」展开态：
 * - 若全局已关闭「默认收起」，始终恢复为直接展开；
 * - 若全局开启「默认收起」，保留用户在进小窗前的当次手动展开/收起选择。
 */
export function resolveRestoredIntroChaptersExpanded(
  savedExpanded: boolean | undefined,
  collapseByDefault: boolean
): boolean {
  if (!collapseByDefault) {
    return true;
  }
  return savedExpanded === true;
}

/** 仅当开启「默认收起」且当前视频存在至少 1 个分段章节时展示单行折叠切换条 */
export function shouldShowIntroChaptersToggleBar(
  collapseByDefault: boolean,
  chaptersCount: number
): boolean {
  return collapseByDefault && Number.isFinite(chaptersCount) && Math.floor(chaptersCount) > 0;
}

/** 判断当前是否应展开渲染简介页「视频章节」横向列表 */
export function shouldShowIntroChaptersContent(
  collapseByDefault: boolean,
  expanded: boolean
): boolean {
  return !collapseByDefault || expanded;
}

/** 判断当前是否需要构建简介页章节 LazyForEach 数据源（默认折叠态下跳过无意义列表条目构建与缩略图挂载） */
export function shouldBuildIntroChapterItems(
  collapseByDefault: boolean,
  expanded: boolean,
  chaptersCount: number
): boolean {
  return shouldShowIntroChaptersContent(collapseByDefault, expanded) &&
    Number.isFinite(chaptersCount) &&
    Math.floor(chaptersCount) > 0;
}

/** 格式化视频章节折叠切换条摘要文案（优先展示当前播放节序与章节名，兼容直板、折叠双栏与平板窄分栏） */
export function formatIntroChaptersSummaryLabel(
  chaptersCount: number,
  activeChapterIdx: number,
  activeChapterTitle: string,
  isCompactSplit: boolean = false
): string {
  const safeCount: number = Number.isFinite(chaptersCount) && chaptersCount > 0 ? Math.floor(chaptersCount) : 0;
  if (safeCount <= 0) {
    return '';
  }
  const safeIdx: number = Number.isFinite(activeChapterIdx) ? Math.floor(activeChapterIdx) : -1;
  const hasActive: boolean = safeIdx >= 0 && safeIdx < safeCount;
  const cleanTitle: string = activeChapterTitle.trim().replace(/\s+/g, ' ');
  if (hasActive) {
    const prefix: string = (isCompactSplit && safeCount >= 100 ? '章节 ' : '视频章节 ') +
      String(safeIdx + 1) + '/' + String(safeCount);
    if (cleanTitle !== '') {
      return prefix + ' · ' + cleanTitle;
    }
    return prefix;
  }
  return '视频章节（' + String(safeCount) + ' 节）';
}

/** 格式化视频章节折叠切换条无障碍朗读文案 */
export function formatIntroChaptersToggleA11y(
  chaptersCount: number,
  activeChapterIdx: number,
  activeChapterTitle: string,
  expanded: boolean
): string {
  const summary: string = formatIntroChaptersSummaryLabel(
    chaptersCount,
    activeChapterIdx,
    activeChapterTitle,
    false
  );
  if (summary === '') {
    return expanded ? '收起视频章节' : '展开视频章节';
  }
  return summary + (expanded ? '，点击收起' : '，点击展开');
}

/** 格式化设置页「详情页默认收起视频章节」动态副标题 */
export function formatIntroCollapseChaptersSubtitle(
  collapseByDefault: boolean,
  compact: boolean = false
): string {
  if (collapseByDefault) {
    return compact
      ? '默认将简介页视频章节收起为单行入口，轻点展开；关闭后恢复直接展开'
      : '默认将简介页视频章节折叠为单行入口，节省首屏空间，轻点即可就地展开查看与跳转；关闭后恢复直接展开';
  }
  return compact
    ? '当前已关闭：进入视频页直接展开视频章节；开启后默认收起为单行'
    : '当前已关闭：进入视频页直接展开视频章节卡片；开启后默认折叠为单行入口';
}

/** 格式化「详情页默认收起视频章节」切换后的轻提示文案 */
export function formatIntroCollapseChaptersToast(collapseByDefault: boolean): string {
  return collapseByDefault
    ? '已开启详情页默认收起视频章节'
    : '已关闭默认收起，详情页直接展开视频章节';
}
