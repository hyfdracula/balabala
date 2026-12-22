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
  | 'about'
  | 'privacy'
  | 'link_guide';

export type SettingsMainSectionTarget =
  | 'none'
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
