/**
 * 设置页搜索命中分发与返回状态机纯逻辑规则（零 SDK 依赖，可直接由 Node 单测验证）：
 * - 将全部搜索命中路由归为三类明确语义：
 *   1. `push_route`（20 个二级设置子页）：保留搜索态与搜索词并收起软键盘，子页返回时直接回到搜索结果页，方便连续调整同类选项；
 *   2. `open_sheet`（本页半模态弹窗类条目 `__exit_confirm__` / `__about__` / `__privacy__` / `__link_guide__`）：保留搜索态与搜索词并收起软键盘，关闭半模态后直接回到搜索结果页；
 *   3. `jump_main_section`（仅存在于总设置页主列表的定位条目 `__ai_content_label__` / `__incognito__` / `__general_group__` / `__simple_mode__`）：退出搜索态并滚动至目标分组；
 * - 统一仲裁设置页顶栏返回钮、系统侧滑返回（onBackPressed）与外接键盘返回（Esc / Alt+Left）的优先级。
 */

export type SettingsSearchHitKind =
  | 'push_route'
  | 'open_sheet'
  | 'jump_main_section';

export type SettingsSearchSheetTarget =
  | 'none'
  | 'exit_confirm'
  | 'image_save_location'
  | 'about'
  | 'check_update'
  | 'privacy'
  | 'link_guide'
  | 'reset_defaults';

export type SettingsMainSectionTarget =
  | 'none'
  | 'top'
  | 'ai_group'
  | 'general_group'
  | 'bottom';

export interface SettingsSearchHitPlan {
  kind: SettingsSearchHitKind;
  keepSearchOpen: boolean;
  clearSearchQuery: boolean;
  shouldDismissKeyboard: boolean;
  nextAutoFocus: boolean;
  sheetTarget: SettingsSearchSheetTarget;
  mainSectionTarget: SettingsMainSectionTarget;
  pushRoute: string;
}

export type SettingsPageBackAction =
  | 'close_sheet'
  | 'close_search'
  | 'pop_page';

export interface SettingsPageBackState {
  hasOpenSheet: boolean;
  searchOpen: boolean;
}

export type SettingsSearchCloseBtnAction =
  | 'clear_query'
  | 'close_search';

export type SettingsSearchViewMode =
  | 'main'
  | 'guide'
  | 'results';

export interface StoryAutoModeToggleUpdate {
  storyAutoVertical: boolean;
  storyAutoAllVideos: boolean;
  toastText: string;
}

/** 设置页顶部与空搜索态「大家常搜」高频引导词（按新用户最常卡壳的高频诉求排序） */
export const SETTINGS_QUICK_GUIDE_CHIPS: string[] = [
  '关闭竖屏模式',
  '下拉全屏',
  '定时关闭',
  '手势方案',
  '后台播放',
  '默认画质',
  '弹幕设置',
  'AI 字幕',
  '简洁模式'
];

/** 中区竖滑进退全屏四态顺序（与 SettingsGesturePage / PlayerMoreOptionsSheet 共用单一真相源） */
export const CENTER_SWIPE_FS_MODES: string[] = [
  'up_enter',
  'down_enter_up_exit',
  'down_enter',
  'off'
];

/** 解析设置页当前内容视图：主列表 / 空搜索新手引导 / 实时搜索结果 */
export function resolveSettingsSearchViewMode(searchOpen: boolean, searchQuery: string): SettingsSearchViewMode {
  if (!searchOpen) {
    return 'main';
  }
  return searchQuery.trim() !== '' ? 'results' : 'guide';
}

/** 判定自动竖屏模式（竖屏视频自动进 Story 或所有视频默认进 Story）是否处于开启状态 */
export function isStoryAutoModeActive(storyAutoVertical: boolean, storyAutoAllVideos: boolean): boolean {
  return storyAutoVertical || storyAutoAllVideos;
}

/**
 * 统一解析「自动竖屏模式」快捷开关的状态迁移：
 * - 关闭时同步关闭 `storyAutoVertical` 与 `storyAutoAllVideos`，避免后者仍强制拉进竖屏模式导致“关不掉”；
 * - 开启时启用 `storyAutoVertical`，保留既有 `storyAutoAllVideos` 选择不强行扩大到横屏视频。
 */
export function resolveStoryAutoModeToggleUpdate(
  _currentAutoVertical: boolean,
  currentAutoAll: boolean,
  nextEnabled: boolean
): StoryAutoModeToggleUpdate {
  if (!nextEnabled) {
    return {
      storyAutoVertical: false,
      storyAutoAllVideos: false,
      toastText: '已关闭自动竖屏模式，后续打开视频将进入普通播放页'
    };
  }
  return {
    storyAutoVertical: true,
    storyAutoAllVideos: currentAutoAll,
    toastText: '已开启竖屏视频自动进竖屏模式（Story 连刷）'
  };
}

/** 中区竖滑进退全屏状态简短标签（供设置列表、搜索结果与联动入口复用） */
export function formatCenterSwipeFsShortLabel(mode: string): string {
  if (mode === 'down_enter_up_exit') {
    return '下滑进 · 上滑退';
  }
  if (mode === 'down_enter') {
    return '下滑进退全屏';
  }
  if (mode === 'off') {
    return '已关闭';
  }
  return '上滑进 · 下滑退';
}

/** 播放工具箱四态快选胶囊文案 */
export function formatCenterSwipeFsPillLabel(mode: string): string {
  if (mode === 'down_enter_up_exit') {
    return '下滑进·上滑退';
  }
  if (mode === 'down_enter') {
    return '下滑进退';
  }
  if (mode === 'off') {
    return '关闭';
  }
  return '上滑进全屏';
}

/** 切换中区竖滑进退全屏模式后的明确轻提示（与 #631 信息区顶缘下拉拉手共存语义保持一致） */
export function formatCenterSwipeFsToast(mode: string): string {
  if (mode === 'down_enter_up_exit') {
    return '已设为画面中区下滑进入全屏 / 上滑退出全屏（仍可由信息区下拉按钮进入竖屏）';
  }
  if (mode === 'down_enter') {
    return '已设为画面中区下滑进入全屏 / 下滑退出全屏（PiliPlus 风格）';
  }
  if (mode === 'off') {
    return '已关闭中区竖滑进退全屏';
  }
  return '已设为上滑进入全屏 / 下滑退出全屏';
}

/**
 * 解析点击设置搜索命中项后的状态迁移与跳转方案：
 * - 跳转到二级子页或在本页打开半模态弹窗时，始终保留 searchOpen 与 searchQuery，并关闭自动获焦与软键盘；
 * - 仅当目标设置在总设置页主列表且必须切回主列表滚动定位时，才退出搜索态。
 */
export function resolveSettingsSearchHitPlan(route: string): SettingsSearchHitPlan {
  const clean: string = route.trim();
  if (clean === '__exit_confirm__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'exit_confirm',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__image_save_location__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'image_save_location',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__about__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'about',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__check_update__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'check_update',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__privacy__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'privacy',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__link_guide__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'link_guide',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__reset_defaults__') {
    return {
      kind: 'open_sheet',
      keepSearchOpen: true,
      clearSearchQuery: false,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'reset_defaults',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  if (clean === '__ai_content_label__') {
    return {
      kind: 'jump_main_section',
      keepSearchOpen: false,
      clearSearchQuery: true,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'none',
      mainSectionTarget: 'ai_group',
      pushRoute: ''
    };
  }
  if (clean === '__incognito__' || clean === '__general_group__') {
    return {
      kind: 'jump_main_section',
      keepSearchOpen: false,
      clearSearchQuery: true,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'none',
      mainSectionTarget: 'general_group',
      pushRoute: ''
    };
  }
  if (clean === '__simple_mode__') {
    return {
      kind: 'jump_main_section',
      keepSearchOpen: false,
      clearSearchQuery: true,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'none',
      mainSectionTarget: 'bottom',
      pushRoute: ''
    };
  }
  if (clean === '') {
    return {
      kind: 'jump_main_section',
      keepSearchOpen: false,
      clearSearchQuery: true,
      shouldDismissKeyboard: true,
      nextAutoFocus: false,
      sheetTarget: 'none',
      mainSectionTarget: 'none',
      pushRoute: ''
    };
  }
  return {
    kind: 'push_route',
    keepSearchOpen: true,
    clearSearchQuery: false,
    shouldDismissKeyboard: true,
    nextAutoFocus: false,
    sheetTarget: 'none',
    mainSectionTarget: 'none',
    pushRoute: clean
  };
}

/**
 * 统一仲裁设置主页返回优先级：
 * 1. 先关闭已打开的半模态弹窗；
 * 2. 若当前处于搜索态（无论是否已输入关键词），退出搜索回到总设置页；
 * 3. 其余情况正常出栈退出设置页。
 */
export function resolveSettingsPageBackAction(state: SettingsPageBackState): SettingsPageBackAction {
  if (state.hasOpenSheet) {
    return 'close_sheet';
  }
  if (state.searchOpen) {
    return 'close_search';
  }
  return 'pop_page';
}

/** 该返回动作是否应由 SettingsPage 内部消费（拦截系统出栈） */
export function shouldConsumeSettingsPageBackAction(action: SettingsPageBackAction): boolean {
  return action !== 'pop_page';
}

/** 点击搜索胶囊右侧清除/关闭按钮时的动作：有词先清空词，无词退出搜索态 */
export function resolveSettingsSearchCloseBtnAction(searchQuery: string): SettingsSearchCloseBtnAction {
  return searchQuery !== '' ? 'clear_query' : 'close_search';
}

/**
 * 设置页单一搜索入口滚动接力阈值（#690）：
 * - 页内搜索胶囊初始位于 topInset + 58vp ~ topInset + 98vp；
 * - 下滑至 y >= 92vp 时页内搜索胶囊底边已完全移至顶栏胶囊上沿（topInset + 6vp）之上，
 *   此时顶栏右侧搜索圆钮接力显现，杜绝任何双入口重叠；
 * - 回滚至 y <= 60vp 时隐藏顶栏搜索圆钮（32vp 迟滞死区防临界抖动），恢复由页内搜索胶囊独占。
 */
export const SETTINGS_HEADER_SEARCH_SHOW_SCROLL_Y: number = 92;
export const SETTINGS_HEADER_SEARCH_HIDE_SCROLL_Y: number = 60;

/** 根据滚动偏移量与先前状态判定页内搜索条是否已滚出视口（带迟滞防抖） */
export function resolveInlineSearchScrolledOut(scrollYVp: number, wasScrolledOut: boolean): boolean {
  if (!Number.isFinite(scrollYVp) || scrollYVp <= 0) {
    return false;
  }
  if (wasScrolledOut) {
    return scrollYVp > SETTINGS_HEADER_SEARCH_HIDE_SCROLL_Y;
  }
  return scrollYVp >= SETTINGS_HEADER_SEARCH_SHOW_SCROLL_Y;
}

/** 判定顶栏右侧搜索圆钮是否显示：仅在非搜索态且页内搜索条已滚出视口时接力显示，保证全屏严格单入口 */
export function shouldShowSettingsHeaderSearchBtn(
  searchOpen: boolean,
  inlineSearchScrolledOut: boolean
): boolean {
  return !searchOpen && inlineSearchScrolledOut;
}
