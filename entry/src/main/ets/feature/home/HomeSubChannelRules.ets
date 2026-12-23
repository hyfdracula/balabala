/**
 * 首页多子分区频道（热门 / 番剧 / 排行 / 直播）纯逻辑状态同步与防错位裁决（零 HarmonyOS SDK 依赖，可直接单测）：
 * 1. 统一维护各频道子分区表与目标下标解析，保证 ShellTopBar / HomeTabPage / HomeChannelPane 契约唯一；
 * 2. 解决外层 Swiper(.cachedCount(1)) 懒挂载导致未挂载频道丢弃命令式 switchSub* 且沿用冷启动过期 initialSub* 的错位问题
 *    （典型场景：冷启动经「动态 -> 全部关注直播 >」跳转，或在「首页」快点「直播 -> 关注」时顶栏高亮「关注」却展示「推荐」直播间）；
 * 3. 解决内层 Swiper 在隐藏态（Visibility.None / 非激活频道 / onAppear 前）丢弃 changeIndex 后的自愈对齐，
 *    同时避免前台正常切页时被二次同步打断 280ms 平滑横滑动画。
 */

export interface HomeSubSpec {
  key: string;
  strId: string;
  numId: number;
}

export const HOT_SUB_SPECS: HomeSubSpec[] = [
  { key: 'popular', strId: 'popular', numId: 0 },
  { key: 'weekly', strId: 'weekly', numId: 0 },
  { key: 'precious', strId: 'precious', numId: 0 }
];

export const BANGUMI_SUB_SPECS: HomeSubSpec[] = [
  { key: '1', strId: '', numId: 1 },
  { key: '4', strId: '', numId: 4 },
  { key: '3', strId: '', numId: 3 },
  { key: '2', strId: '', numId: 2 },
  { key: '5', strId: '', numId: 5 }
];

export const RANK_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0 },
  { key: '1', strId: '', numId: 1 },
  { key: '3', strId: '', numId: 3 },
  { key: '4', strId: '', numId: 4 },
  { key: '36', strId: '', numId: 36 },
  { key: '188', strId: '', numId: 188 },
  { key: '234', strId: '', numId: 234 },
  { key: '223', strId: '', numId: 223 },
  { key: '160', strId: '', numId: 160 },
  { key: '211', strId: '', numId: 211 },
  { key: '119', strId: '', numId: 119 },
  { key: '181', strId: '', numId: 181 }
];

export const LIVE_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0 },
  { key: '-1', strId: '', numId: -1 },
  { key: '2', strId: '', numId: 2 },
  { key: '3', strId: '', numId: 3 },
  { key: '6', strId: '', numId: 6 },
  { key: '1', strId: '', numId: 1 },
  { key: '9', strId: '', numId: 9 },
  { key: '5', strId: '', numId: 5 }
];

export function subSpecsForTab(tabId: string): HomeSubSpec[] {
  if (tabId === 'hot') {
    return HOT_SUB_SPECS;
  }
  if (tabId === 'bangumi') {
    return BANGUMI_SUB_SPECS;
  }
  if (tabId === 'rank') {
    return RANK_SUB_SPECS;
  }
  if (tabId === 'live') {
    return LIVE_SUB_SPECS;
  }
  return [];
}

export function resolveHomeSubIndex(tabId: string, subStr: string, subNum: number): number {
  const specs: HomeSubSpec[] = subSpecsForTab(tabId);
  if (specs.length === 0) {
    return 0;
  }
  if (tabId === 'hot') {
    for (let i = 0; i < specs.length; i++) {
      if (specs[i].strId === subStr) {
        return i;
      }
    }
    return 0;
  }
  if (!Number.isFinite(subNum)) {
    return 0;
  }
  for (let i = 0; i < specs.length; i++) {
    if (specs[i].numId === subNum) {
      return i;
    }
  }
  return 0;
}

export interface InitialHomeSubResolution {
  subStr: string;
  subNum: number;
  index: number;
}

/**
 * 解析频道容器首次挂载（aboutToAppear）时应落位的权威子分区：
 * - 优先采纳挂载前通过 HomePaneBridge 缓冲的 pendingSubStr/pendingSubNum（覆盖外层 Swiper 懒挂载期外部切换），
 * - 无缓冲时使用响应式 @Prop selectedSubStr/selectedSubNum，杜绝继续沿用冷启动旧初值。
 */
export function resolveInitialHomeSubSelection(
  tabId: string,
  propSubStr: string,
  propSubNum: number,
  pendingSubStr: string | undefined,
  pendingSubNum: number | undefined
): InitialHomeSubResolution {
  const effStr: string = (pendingSubStr !== undefined && pendingSubStr !== '') ? pendingSubStr : propSubStr;
  const effNum: number = (pendingSubNum !== undefined && Number.isFinite(pendingSubNum)) ? pendingSubNum : propSubNum;
  return {
    subStr: effStr,
    subNum: effNum,
    index: resolveHomeSubIndex(tabId, effStr, effNum)
  };
}

export type HomeSubAnimMode = 'none' | 'default' | 'fast';

export interface HomeSubSyncInput {
  tabId: string;
  selectedSubStr: string;
  selectedSubNum: number;
  currentActiveSubIdx: number;
  dispatchedSwiperIdx: number;
  actualSwiperIdx: number;
  swiperReady: boolean;
  paneActive: boolean;
  shellVisible: boolean;
  allowAnimate: boolean;
}

export interface HomeSubSyncPlan {
  targetIdx: number;
  targetKey: string;
  subChanged: boolean;
  needsSwiperSync: boolean;
  animMode: HomeSubAnimMode;
  markDispatched: boolean;
  shouldEnsureLoaded: boolean;
  shouldResetBars: boolean;
}

/**
 * 计算二级子分区 Swiper 同步动作：
 * - 当前可见且目标下标已下发（dispatchedSwiperIdx === targetIdx）时不重复触发 changeIndex，保护 280ms 丝滑横滑动画；
 * - 隐藏态（!paneActive || !shellVisible || !swiperReady）禁止标记 markDispatched，待恢复可见或 onAppear 时以 NO_ANIMATION 自愈对齐；
 * - 目标下标相对当前或已渲染下标存在漂移时，始终触发对应子画布的 ensureLoaded 幂等加载。
 */
export function resolveHomeSubChannelSyncPlan(input: HomeSubSyncInput): HomeSubSyncPlan {
  const specs: HomeSubSpec[] = subSpecsForTab(input.tabId);
  if (specs.length === 0) {
    return {
      targetIdx: -1,
      targetKey: '',
      subChanged: false,
      needsSwiperSync: false,
      animMode: 'none',
      markDispatched: false,
      shouldEnsureLoaded: false,
      shouldResetBars: false
    };
  }
  const targetIdx: number = resolveHomeSubIndex(input.tabId, input.selectedSubStr, input.selectedSubNum);
  const targetKey: string = specs[targetIdx].key;
  const subChanged: boolean = targetIdx !== input.currentActiveSubIdx;
  const visibleNow: boolean = input.swiperReady && input.paneActive && input.shellVisible;
  const swiperNeedsAlign: boolean = input.swiperReady && (
    subChanged ||
    input.dispatchedSwiperIdx !== targetIdx ||
    (input.dispatchedSwiperIdx < 0 && input.actualSwiperIdx !== targetIdx)
  );
  let animMode: HomeSubAnimMode = 'none';
  if (visibleNow && input.allowAnimate && subChanged) {
    animMode = Math.abs(targetIdx - input.currentActiveSubIdx) > 1 ? 'fast' : 'default';
  }
  const shouldEnsureLoaded: boolean = input.paneActive && (subChanged || swiperNeedsAlign);
  const shouldResetBars: boolean = subChanged && input.paneActive && input.shellVisible;
  return {
    targetIdx: targetIdx,
    targetKey: targetKey,
    subChanged: subChanged,
    needsSwiperSync: swiperNeedsAlign,
    animMode: animMode,
    markDispatched: visibleNow,
    shouldEnsureLoaded: shouldEnsureLoaded,
    shouldResetBars: shouldResetBars
  };
}
