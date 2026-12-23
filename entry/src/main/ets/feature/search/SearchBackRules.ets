/**
 * 搜索页返回状态机与结果态重置纯逻辑规则（零 SDK 依赖，可直接由 Node 单测验证）：
 * - 统一仲裁搜索页顶栏返回钮、系统侧滑返回（onBackPressed）与外接键盘返回（Esc / Alt+Left）的优先级；
 * - 区分「从搜索主页（历史/发现/热搜）发起搜索」与「外部带 initialKeyword 直达结果（如播放页标签）」两种入口语义；
 * - 统一生成退回搜索主页时的状态重置与在途请求作废方案，避免旧响应回写、筛选条件残留或软键盘弹起遮挡热搜榜。
 */

export type SearchBackAction =
  | 'close_history_sheet'
  | 'close_order_sheet'
  | 'close_hot_ranking_sheet'
  | 'exit_history_edit'
  | 'close_tab_popup'
  | 'return_to_landing'
  | 'pop_page';

export interface SearchBackState {
  historyActionSheetOpen: boolean;
  orderSheetOpen?: boolean;
  hotRankingSheetOpen?: boolean;
  historyEditMode: boolean;
  tabPopupOpen: boolean;
  searched: boolean;
  enteredFromLanding: boolean;
}

export interface SearchLandingResetPlan {
  shouldBumpSearchSeq: boolean;
  nextSearched: boolean;
  nextLoading: boolean;
  nextErrorMsg: string;
  nextTabPopupOpen: boolean;
  nextFilterBarOpen: boolean;
  nextIncludeKw: string;
  nextExcludeKw: string;
  nextActiveTab: string;
  nextVideoOrder: string;
  nextVideoDuration: number;
  nextPageNum: number;
  nextArticleOrder: string;
  nextArticleCategoryId: number;
  nextArticlePageNum: number;
  clearResults: boolean;
  nextEnteredFromLanding: boolean;
  shouldBlurInput: boolean;
  shouldClearQuery: boolean;
}

/**
 * 判断进入 SearchPage 时是否经过了搜索主页（搜索框 + 历史/发现/热搜）：
 * - 首页顶栏/底栏/快捷键进入：initialKeyword 为空，用户从搜索主页发起搜索 -> true；
 * - 播放页点击标签直达：initialKeyword 非空，用户未经过搜索主页 -> false（返回直接回播放页；若随后清空进入搜索主页则转为 true）。
 */
export function resolveInitialSearchLandingVisited(initialKeyword: string): boolean {
  return initialKeyword.trim() === '';
}

/**
 * 搜索页返回动作统一仲裁：
 * 1. 关闭历史长按半模态 / 板块排序半模态；
 * 2. 退出搜索历史批量编辑态；
 * 3. 收起搜索结果分类下拉浮层；
 * 4. 位于搜索结果态且经由搜索主页进入 -> 退回搜索主页（历史/发现/热搜），不直接退出到首页；
 * 5. 其余情况（已在搜索主页，或外部带词直达且未访问过搜索主页）-> 正常出栈退出 SearchPage。
 */
export function resolveSearchBackAction(state: SearchBackState): SearchBackAction {
  if (state.historyActionSheetOpen) {
    return 'close_history_sheet';
  }
  if (state.orderSheetOpen === true) {
    return 'close_order_sheet';
  }
  if (state.hotRankingSheetOpen === true) {
    return 'close_hot_ranking_sheet';
  }
  if (state.historyEditMode) {
    return 'exit_history_edit';
  }
  if (state.tabPopupOpen) {
    return 'close_tab_popup';
  }
  if (state.searched && state.enteredFromLanding) {
    return 'return_to_landing';
  }
  return 'pop_page';
}

/** 该返回动作是否应由当前 SearchPage 内部消费（拦截系统出栈） */
export function shouldConsumeSearchBackAction(action: SearchBackAction): boolean {
  return action !== 'pop_page';
}

/** 生成从搜索结果态退回搜索主页的原子重置方案 */
export function buildSearchLandingResetPlan(
  hasActiveSearchOrResults: boolean,
  clearQuery: boolean,
  blurInput: boolean
): SearchLandingResetPlan {
  return {
    shouldBumpSearchSeq: hasActiveSearchOrResults,
    nextSearched: false,
    nextLoading: false,
    nextErrorMsg: '',
    nextTabPopupOpen: false,
    nextFilterBarOpen: false,
    nextIncludeKw: '',
    nextExcludeKw: '',
    nextActiveTab: 'video',
    nextVideoOrder: 'totalrank',
    nextVideoDuration: 0,
    nextPageNum: 1,
    nextArticleOrder: 'totalrank',
    nextArticleCategoryId: 0,
    nextArticlePageNum: 1,
    clearResults: hasActiveSearchOrResults,
    nextEnteredFromLanding: true,
    shouldBlurInput: blurInput,
    shouldClearQuery: clearQuery
  };
}

/** 校验异步搜索响应是否已过期（页面销毁、被新请求/退回搜索主页取代、或已不在结果态） */
export function isStaleSearchResponse(
  pageDisposed: boolean,
  reqSeq: number,
  currentSeq: number,
  searched: boolean
): boolean {
  return pageDisposed || reqSeq !== currentSeq || !searched;
}
