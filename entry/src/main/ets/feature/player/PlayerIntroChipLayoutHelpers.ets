/**
 * 播放页详情区「合集·系列」与「视频标签」展示排版纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认 `playerIntroWrapChips = false` 维持既有单行横向滑动样式，严格遵守新旧体验并存原则；
 * - 开启后切换为多行自动换行完整展示（`FlexWrap.Wrap`），无需左右滑动即可看全合集·系列与视频标签，
 *   并消除内层横向 Scroll 与简介/评论页签左滑手势的竞争；
 * - 统一收口展示条数上限、溢出提示标签、长标题/长标签安全最大宽度与标签去重清洗，确保直板/折叠/平板/分栏一致。
 */

export const PLAYER_INTRO_WRAP_CHIPS_DEFAULT: boolean = false;

export const PLAYER_INTRO_COLLECTIONS_SCROLL_LIMIT: number = 8;

export const PLAYER_INTRO_COLLECTIONS_WRAP_LIMIT: number = 12;

export type PlayerIntroChipLayoutMode = 'scroll' | 'wrap';

export interface IntroCollectionSliceResult<T> {
  visible: T[];
  overflowCount: number;
  totalCount: number;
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

/** 格式化设置切换后的轻提示文案 */
export function formatIntroWrapChipsToast(wrapChips: boolean): string {
  return wrapChips
    ? '已开启详情页合集·系列与标签换行显示'
    : '已恢复合集·系列与标签单行横向滑动';
}
