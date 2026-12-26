/**
 * 播放页详情区「合集·系列」与「视频标签」展示排版纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认 `playerIntroWrapChips = true` 直接采用多行自动换行完整展示（`FlexWrap.Wrap`），无需左右滑动即可看全
 *   合集·系列与视频标签，并消除内层横向 Scroll 与简介/评论页签左滑手势的竞争；
 * - 严格遵守新旧体验并存原则：用户仍可在设置页手动关闭切回单行横向滑动，通过一次性升级迁移键确保从 v1.8.4
 *   升级上来时温和迁移至换行默认，而迁移后用户的手动关闭选择将被永久保留；
 * - 统一收口展示条数上限、溢出提示标签、长标题/长标签安全最大宽度与标签去重清洗，确保直板/折叠/平板/分栏一致。
 */

export const PLAYER_INTRO_WRAP_CHIPS_DEFAULT: boolean = true;

export const PLAYER_INTRO_SHOW_VIDEO_TAGS_DEFAULT: boolean = true;

export const PLAYER_INTRO_COLLAPSE_CHIPS_DEFAULT: boolean = true;

/** 一次性升级迁移标记：将 v1.8.4 默认关闭（false）遗留配置温和迁至默认开启（true），之后永久尊重用户手动切换。 */
export const PLAYER_INTRO_WRAP_CHIPS_MIGRATION_KEY: string = 'migrated_player_intro_wrap_chips_v1';

export const PLAYER_INTRO_COLLECTIONS_SCROLL_LIMIT: number = 8;

export const PLAYER_INTRO_COLLECTIONS_WRAP_LIMIT: number = 12;

export type PlayerIntroChipLayoutMode = 'scroll' | 'wrap';

export interface PlayerIntroWrapChipsMigrationResult {
  nextValue: boolean;
  needPersist: boolean;
}

export interface IntroCollectionSliceResult<T> {
  visible: T[];
  overflowCount: number;
  totalCount: number;
}

/**
 * 旧版本升级一次性迁移决策：
 * - `isOverride === true`（备份导入预览/恢复 JSON）或已迁移过时，原样保留 `currentValue`，绝不覆盖用户手动切换偏好；
 * - 首次从 v1.8.4（遗留默认 `false`）升级上来时，一次性迁移为默认 `true` 并要求落盘写入迁移标记。
 */
export function resolvePlayerIntroWrapChipsMigration(
  currentValue: boolean,
  isOverride: boolean,
  alreadyMigrated: boolean
): PlayerIntroWrapChipsMigrationResult {
  if (isOverride || alreadyMigrated) {
    return { nextValue: currentValue, needPersist: false };
  }
  return { nextValue: PLAYER_INTRO_WRAP_CHIPS_DEFAULT, needPersist: true };
}

/** 解析简介区合集·系列与标签的当前排版模式 */
export function resolvePlayerIntroChipLayoutMode(wrapChips: boolean): PlayerIntroChipLayoutMode {
  return wrapChips ? 'wrap' : 'scroll';
}

/**
 * 裁剪简介区「合集·系列」可见胶囊列表：
 * - 单行滑动模式维持历史上限 8 条（不追加溢出胶囊，保证既有视觉零变化）；
 * - 换行完整模式优先全量展示；若总数不超过 `WRAP_LIMIT + 1`（13 条）直接全部展示，避免出现仅多 1 条却显示「更多 +1」的冗余胶囊；
 *   超过 13 条时展示前 12 条并返回剩余数量 `overflowCount`，供尾部「更多 +N」胶囊直达 UP 主全部合集·系列页。
 */
export function resolveIntroVisibleCollections<T>(
  items: T[],
  wrapChips: boolean
): IntroCollectionSliceResult<T> {
  const total: number = items.length;
  if (total === 0) {
    return {
      visible: [],
      overflowCount: 0,
      totalCount: 0
    };
  }
  if (!wrapChips) {
    return {
      visible: items.slice(0, PLAYER_INTRO_COLLECTIONS_SCROLL_LIMIT),
      overflowCount: 0,
      totalCount: total
    };
  }
  if (total <= PLAYER_INTRO_COLLECTIONS_WRAP_LIMIT + 1) {
    return {
      visible: items.slice(),
      overflowCount: 0,
      totalCount: total
    };
  }
  return {
    visible: items.slice(0, PLAYER_INTRO_COLLECTIONS_WRAP_LIMIT),
    overflowCount: total - PLAYER_INTRO_COLLECTIONS_WRAP_LIMIT,
    totalCount: total
  };
}

/** 清洗并去重视频标签列表（防止缓存或小窗快照带入空白或重复标签触发 ForEach 键冲突） */
export function normalizeIntroVideoTags(rawTags: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < rawTags.length; i++) {
    const trimmed: string = rawTags[i].trim();
    if (trimmed !== '' && out.indexOf(trimmed) < 0) {
      out.push(trimmed);
    }
  }
  return out;
}

/** 判定单个 UP 主合集/系列项是否为直播回放高亮项 */
export function isIntroCollectionLiveReplay(kind: string, title: string, isLiveReplay?: boolean): boolean {
  return isLiveReplay === true || (kind === 'series' && title.indexOf('直播回放') >= 0);
}

/** 计算合集·系列胶囊标题最大宽度（单行模式保持历史 138vp；换行模式在宽屏适度放宽并兼容窄分栏） */
export function resolveIntroCollectionTitleMaxWidth(wrapChips: boolean, isCompactSplit: boolean): number {
  if (!wrapChips) {
    return 138;
  }
  return isCompactSplit ? 128 : 168;
}

/** 计算视频标签胶囊最大宽度（防止超长标签在换行容器或窄分栏中撑破单行胶囊） */
export function resolveIntroTagChipMaxWidth(isCompactSplit: boolean): number {
  return isCompactSplit ? 196 : 240;
}

/** 格式化换行模式尾部合集溢出胶囊文案 */
export function formatIntroCollectionsMoreLabel(overflowCount: number): string {
  const safe: number = Number.isFinite(overflowCount) ? Math.floor(overflowCount) : 0;
  return safe > 0 ? ('更多 +' + String(safe)) : '';
}

/** 格式化设置页「详情页合集·系列与标签换行显示」动态副标题 */
export function formatIntroWrapChipsSubtitle(wrapChips: boolean, compact: boolean = false): string {
  if (wrapChips) {
    return compact
      ? '当前默认：在简介页自动换行完整展示合集·系列与视频标签，无需左右滑动；关闭后切回单行横向滑动'
      : '当前默认：在简介页自动换行完整展示合集·系列与视频标签，无需左右滑动并减少左滑进评论区误触；关闭后切回单行横向滑动';
  }
  return compact
    ? '当前已关闭：合集·系列与视频标签单行左右滑动；开启后自动换行完整展示'
    : '当前已关闭：合集·系列与视频标签保持单行横向滑动；开启后自动换行完整展示并减少左滑进评论区误触';
}

/** 格式化设置切换后的轻提示文案 */
export function formatIntroWrapChipsToast(wrapChips: boolean): string {
  return wrapChips
    ? '已开启详情页合集·系列与标签换行显示'
    : '已切回合集·系列与标签单行横向滑动';
}

/** 判断详情页是否应拉取视频标签接口（关闭「详情页显示视频标签」或直播间时直接跳过多余请求） */
export function shouldFetchIntroVideoTags(
  showVideoTags: boolean,
  isLive: boolean,
  bvid: string
): boolean {
  return showVideoTags && !isLive && bvid.trim() !== '';
}

/** 判断详情页是否应渲染视频标签区（受设置开关、非直播态及有效去重标签列表共同约束） */
export function shouldShowIntroVideoTags(
  showVideoTags: boolean,
  isLive: boolean,
  rawTags: string[]
): boolean {
  return showVideoTags && !isLive && normalizeIntroVideoTags(rawTags).length > 0;
}

/** 格式化设置页「详情页显示视频标签」动态副标题 */
export function formatIntroShowVideoTagsSubtitle(showVideoTags: boolean, compact: boolean = false): string {
  if (showVideoTags) {
    return compact
      ? '默认在简介页展示视频标签，点击可按标签搜索；关闭后隐藏标签区'
      : '默认在简介页展示视频 # 标签胶囊，点击可按标签搜索；关闭后隐藏视频标签区并减少多余请求';
  }
  return compact
    ? '当前已隐藏简介页视频标签区；开启后恢复显示'
    : '当前已隐藏简介页视频 # 标签区，保留更简洁的详情排版；开启后恢复展示';
}

/** 格式化「详情页显示视频标签」切换后的轻提示文案 */
export function formatIntroShowVideoTagsToast(showVideoTags: boolean): string {
  return showVideoTags
    ? '已开启详情页显示视频标签'
    : '已隐藏详情页视频标签';
}

/** 判断详情页是否存在可展示的 UP 主「合集·系列」入口 */
export function shouldShowIntroOwnerCollections(
  isLive: boolean,
  isBangumi: boolean,
  collectionCount: number
): boolean {
  if (isLive || isBangumi) {
    return false;
  }
  return Number.isFinite(collectionCount) && Math.floor(collectionCount) > 0;
}

/** 计算进入视频详情页时「合集·系列与视频标签」区域的初始展开态（默认收起开启时初始折叠） */
export function resolveInitialIntroChipsExpanded(collapseByDefault: boolean): boolean {
  return !collapseByDefault;
}

/**
 * 结算应用内小窗最大化恢复后的「合集·系列与视频标签」展开态：
 * - 若全局已关闭「默认收起」，始终恢复为直接展开；
 * - 若全局开启「默认收起」，保留用户在进小窗前的当次手动展开/收起选择。
 */
export function resolveRestoredIntroChipsExpanded(
  savedExpanded: boolean | undefined,
  collapseByDefault: boolean
): boolean {
  if (!collapseByDefault) {
    return true;
  }
  return savedExpanded === true;
}

/** 仅当开启「默认收起」且当前视频实际存在合集·系列或视频标签时才展示单行折叠切换条 */
export function shouldShowIntroChipsToggleBar(
  collapseByDefault: boolean,
  hasCollections: boolean,
  hasTags: boolean
): boolean {
  return collapseByDefault && (hasCollections || hasTags);
}

/** 判断当前是否应展开渲染「合集·系列」与「视频标签」胶囊内容 */
export function shouldShowIntroChipsContent(
  collapseByDefault: boolean,
  expanded: boolean
): boolean {
  return !collapseByDefault || expanded;
}

/** 格式化折叠切换条摘要文案（按实际可用项动态拼装，兼容直板、折叠双栏与平板窄分栏） */
export function formatIntroChipsSummaryLabel(
  collectionsCount: number,
  tagsCount: number,
  isCompactSplit: boolean = false
): string {
  const safeCols: number = Number.isFinite(collectionsCount) && collectionsCount > 0 ? Math.floor(collectionsCount) : 0;
  const safeTags: number = Number.isFinite(tagsCount) && tagsCount > 0 ? Math.floor(tagsCount) : 0;
  if (safeCols > 0 && safeTags > 0) {
    if (isCompactSplit && (safeCols >= 100 || safeTags >= 100)) {
      return '合集 ' + String(safeCols) + ' · 标签 ' + String(safeTags);
    }
    return '合集·系列 ' + String(safeCols) + ' · 标签 ' + String(safeTags);
  }
  if (safeCols > 0) {
    return '合集·系列 ' + String(safeCols);
  }
  if (safeTags > 0) {
    return '视频标签 ' + String(safeTags);
  }
  return '';
}

/** 格式化折叠切换条无障碍朗读文案 */
export function formatIntroChipsToggleA11y(
  collectionsCount: number,
  tagsCount: number,
  expanded: boolean
): string {
  const summary: string = formatIntroChipsSummaryLabel(collectionsCount, tagsCount, false);
  if (summary === '') {
    return expanded ? '收起合集与标签' : '展开合集与标签';
  }
  return summary + (expanded ? '，点击收起' : '，点击展开');
}

/** 格式化设置页「详情页默认收起合集·系列与标签」动态副标题 */
export function formatIntroCollapseChipsSubtitle(collapseByDefault: boolean, compact: boolean = false): string {
  if (collapseByDefault) {
    return compact
      ? '默认将简介页合集·系列与标签折叠为单行，轻点展开；关闭后恢复直接展开'
      : '默认将简介页 UP 主合集·系列与视频标签收起为单行入口，腾出首屏展示相关推荐，轻点即可就地展开；关闭后恢复直接展开';
  }
  return compact
    ? '当前已关闭：进入视频页直接展开合集·系列与标签；开启后默认收起为单行'
    : '当前已关闭：进入视频页直接展开展示 UP 主合集·系列与视频标签；开启后默认折叠为单行入口';
}

/** 格式化「详情页默认收起合集·系列与标签」切换后的轻提示文案（控制单行展示不孤字折行） */
export function formatIntroCollapseChipsToast(collapseByDefault: boolean): string {
  return collapseByDefault
    ? '已开启详情页默认收起合集与标签'
    : '已关闭默认收起，详情页直接展开合集与标签';
}
