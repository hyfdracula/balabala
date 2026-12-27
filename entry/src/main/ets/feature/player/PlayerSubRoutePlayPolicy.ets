/**
 * 播放页应用内跳页（如进入 UP 主空间、搜索、网页、设置等子页面）播放连续性纯逻辑策略模块
 * （零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一规范化三档策略：
 *   1. `'pause'`（默认）：进入子页面时温和暂停且不污染 userPausedIntent，返回播放页自动恢复播放；
 *   2. `'keep_playing'`：进入非媒体子页面时保持继续播放，切入新视频/直播/Story 时 0ms 静音让权；
 *   3. `'in_app_pip'`：播放中进入非媒体子页面时无缝借出播放器至应用内悬浮小窗，返回播放页或点小窗还原时零重载收回；
 * - 统一收口子路由媒体类型识别、遮挡行为仲裁、返回收回仲裁与小窗还原栈归位决策。
 */

export type PlayerSubRoutePlayMode = 'pause' | 'keep_playing' | 'in_app_pip';

export const PLAYER_SUB_ROUTE_PLAY_PAUSE: PlayerSubRoutePlayMode = 'pause';
export const PLAYER_SUB_ROUTE_PLAY_KEEP: PlayerSubRoutePlayMode = 'keep_playing';
export const PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP: PlayerSubRoutePlayMode = 'in_app_pip';
export const PLAYER_SUB_ROUTE_PLAY_DEFAULT: PlayerSubRoutePlayMode = PLAYER_SUB_ROUTE_PLAY_PAUSE;

export const PLAYER_SUB_ROUTE_PLAY_MODES: PlayerSubRoutePlayMode[] = [
  PLAYER_SUB_ROUTE_PLAY_PAUSE,
  PLAYER_SUB_ROUTE_PLAY_KEEP,
  PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP
];

export type PlayerSubRouteCoverAction =
  | 'pause_and_resume_on_return'
  | 'keep_playing'
  | 'open_in_app_pip'
  | 'pause_no_resume';

export type PlayerSubRouteReturnAction =
  | 'none'
  | 'reclaim_same_media'
  | 'reclaim_switched_media'
  | 'revive_paused_after_pip_closed';

export type PipExpandStackAction = 'pop_to_host' | 'push_fresh';

export interface PlayerSubRouteCoverInput {
  mode: string;
  inAppPipEnabled: boolean;
  coveringRouteName: string;
  isActivelyPlaying: boolean;
  isUserPaused: boolean;
  canOpenInAppPip: boolean;
  audioOnlyMode: boolean;
  vrModeActive: boolean;
  remoteCastActive: boolean;
  dataSaverOrCellularHold: boolean;
  completedAtEnd: boolean;
}

export interface PlayerSubRouteReturnInput {
  wasLentToInAppPip: boolean;
  lentMediaKey: string;
  activePipMediaKey: string;
  hasLiveReclaimedCtrl: boolean;
  hasSwitchedPayload: boolean;
}

export interface SubRouteModeOptionMeta {
  id: PlayerSubRoutePlayMode;
  label: string;
  desc: string;
}

export function normalizePlayerSubRoutePlayMode(raw: string): PlayerSubRoutePlayMode {
  if (raw === PLAYER_SUB_ROUTE_PLAY_KEEP) {
    return PLAYER_SUB_ROUTE_PLAY_KEEP;
  }
  if (raw === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    return PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP;
  }
  return PLAYER_SUB_ROUTE_PLAY_PAUSE;
}

export function playerSubRoutePlayModeShortLabel(raw: string, inAppPipEnabled: boolean = true): string {
  const mode: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(raw);
  if (mode === PLAYER_SUB_ROUTE_PLAY_KEEP) {
    return '保持播放';
  }
  if (mode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    return inAppPipEnabled ? '自动转小窗' : '暂停并续播';
  }
  return '暂停并续播';
}

export function playerSubRoutePlayModeOptionMetas(): SubRouteModeOptionMeta[] {
  return [
    {
      id: PLAYER_SUB_ROUTE_PLAY_PAUSE,
      label: '暂停播放，返回自动续播（默认）',
      desc: '进入 UP 主空间、搜索或网页等应用内页面时暂停视频，返回播放页后自动恢复播放'
    },
    {
      id: PLAYER_SUB_ROUTE_PLAY_KEEP,
      label: '保持继续播放',
      desc: '进入 UP 主空间、搜索或网页等页面时视频不暂停，持续保持声音播放；点击新视频时自动停止旧视频'
    },
    {
      id: PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP,
      label: '自动转为应用内小窗',
      desc: '播放中进入 UP 主空间、搜索或网页等页面时自动转为悬浮小窗继续看，返回播放页或点还原自动无缝收回'
    }
  ];
}

export function playerSubRoutePlayModeSubtitle(raw: string, inAppPipEnabled: boolean): string {
  const mode: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(raw);
  if (mode === PLAYER_SUB_ROUTE_PLAY_KEEP) {
    return '进入 UP 主空间、搜索等应用内页面时视频保持播放不中断，打开新视频自动切换';
  }
  if (mode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    if (!inAppPipEnabled) {
      return '当前已关闭「启用应用内悬浮小窗」，将回退为跳页暂停并在返回后自动续播';
    }
    return '播放中进入 UP 主空间、搜索等页面时自动转为悬浮小窗继续看，返回播放页无缝收回';
  }
  return '进入 UP 主空间、搜索等页面时暂停视频，返回播放页自动续播（可改为保持播放或自动转小窗）';
}

export function playerSubRoutePlayModeToast(raw: string, autoEnabledInAppPip: boolean): string {
  const mode: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(raw);
  if (mode === PLAYER_SUB_ROUTE_PLAY_KEEP) {
    return '已设为应用内跳页保持继续播放';
  }
  if (mode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    return autoEnabledInAppPip
      ? '已设为应用内跳页自动转小窗，并已自动开启「启用应用内悬浮小窗」'
      : '已设为应用内跳页自动转为应用内悬浮小窗';
  }
  return '已设为应用内跳页暂停播放，返回后自动续播';
}

/** 识别媒体播放目标路由：切入其他播放页或竖屏 Story 时必须暂停让权，绝不叠加双路声音或弹小窗 */
export function isMediaDestinationRouteName(routeName: string): boolean {
  return routeName === 'player' || routeName === 'story';
}

/**
 * 从当前 Navigation 栈路径解析直接遮挡本页的子路由名：
 * - 若本页不再位于栈内或仍是栈顶，返回空串 `''`；
 * - 若上方已压入子页面（如 `up_space` / `search` / `web_view` / `story`），返回 `pathNames[ownStackIndex + 1]`。
 */
export function resolveCoveringChildRouteName(
  pathNames: string[],
  ownStackIndex: number,
  ownRouteName: string = 'player'
): string {
  if (ownStackIndex < 0 || ownStackIndex + 1 >= pathNames.length) {
    return '';
  }
  if (pathNames[ownStackIndex] !== ownRouteName) {
    return '';
  }
  const child: string = pathNames[ownStackIndex + 1];
  return child !== undefined ? child : '';
}

/**
 * 播放页被应用内子路由遮挡（onHidden 且未退栈）时的统一播放连续性决策：
 * 1. 遮挡方为媒体路由（player / story）或非有效覆盖 -> `pause_no_resume`（交给目标媒体页接管）；
 * 2. 正在远程投屏 -> `keep_playing`（避免打断电视端投屏与本机代理）；
 * 3. 处于流量拦截/省流阻断、已主动暂停、未在播或已播完 -> `pause_no_resume`（绝不给已暂停视频弹小窗或强行续播）；
 * 4. 在播状态下按三档偏好决策：
 *    - `'keep_playing'` -> `keep_playing`；
 *    - `'in_app_pip'` -> 纯音频听视频保持 `keep_playing`；开启应用内小窗且具备无缝转小窗条件时 `open_in_app_pip`；
 *      若全局关闭了应用内小窗则安全退回 `pause_and_resume_on_return`；若临时因 VR/未就绪无法小窗则平滑降级 `keep_playing`；
 *    - `'pause'`（默认） -> `pause_and_resume_on_return`。
 */
export function resolvePlayerSubRouteCoverAction(input: PlayerSubRouteCoverInput): PlayerSubRouteCoverAction {
  if (input.coveringRouteName === '' || isMediaDestinationRouteName(input.coveringRouteName)) {
    return 'pause_no_resume';
  }
  if (input.remoteCastActive) {
    return 'keep_playing';
  }
  if (input.dataSaverOrCellularHold || !input.isActivelyPlaying || input.isUserPaused || input.completedAtEnd) {
    return 'pause_no_resume';
  }
  const mode: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(input.mode);
  if (mode === PLAYER_SUB_ROUTE_PLAY_KEEP) {
    return 'keep_playing';
  }
  if (mode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    if (input.audioOnlyMode) {
      return 'keep_playing';
    }
    if (!input.inAppPipEnabled) {
      return 'pause_and_resume_on_return';
    }
    if (input.canOpenInAppPip && !input.vrModeActive) {
      return 'open_in_app_pip';
    }
    return 'keep_playing';
  }
  return 'pause_and_resume_on_return';
}

/**
 * 借出播放器给应用内小窗后返回原播放页（onShown）时的收回决策：
 * - 同媒体仍在小窗存活 -> `reclaim_same_media`（热换绑 Surface，零重载无缝衔接）；
 * - 小窗期间用户切换了上下集/推荐视频 -> `reclaim_switched_media`（同步切至新视频并继承播放态与进度）；
 * - 小窗已被用户关闭或被新视频顶掉 -> `revive_paused_after_pip_closed`（以暂停态在最新进度复活，绝不突然外放）。
 */
export function resolvePlayerSubRouteReturnAction(input: PlayerSubRouteReturnInput): PlayerSubRouteReturnAction {
  if (!input.wasLentToInAppPip) {
    return 'none';
  }
  if (input.hasLiveReclaimedCtrl) {
    if (input.lentMediaKey !== '' && input.activePipMediaKey !== '' && input.activePipMediaKey !== input.lentMediaKey) {
      return input.hasSwitchedPayload ? 'reclaim_switched_media' : 'reclaim_same_media';
    }
    return 'reclaim_same_media';
  }
  return 'revive_paused_after_pip_closed';
}

/**
 * 应用内悬浮小窗点击「展开/还原完整播放页」时的导航栈落点决策：
 * - 当该小窗是由仍滞留在栈中的某 `PlayerPage` 跳页借出且未切集，且目标宿主仍在栈中位于当前栈顶之下时，
 *   直接 `pop_to_host` 弹回原 `PlayerPage`（零重复实例，完整保留评论滚动位置与状态，并触发无缝热收回）；
 * - 其他任意场景（退出播放页后进小窗、已切集、栈已被清空等）一律 `push_fresh`。
 */
export function resolvePipExpandStackAction(
  pathNames: string[],
  coverHostStackIndex: number | undefined,
  sameMediaAsHost: boolean
): PipExpandStackAction {
  if (!sameMediaAsHost || coverHostStackIndex === undefined || !Number.isFinite(coverHostStackIndex)) {
    return 'push_fresh';
  }
  const idx: number = Math.floor(coverHostStackIndex);
  if (idx < 0 || idx + 1 >= pathNames.length) {
    return 'push_fresh';
  }
  if (pathNames[idx] !== 'player') {
    return 'push_fresh';
  }
  return 'pop_to_host';
}

/** Story 竖屏连刷被非媒体子页面覆盖时的精简决策（Story 不借出应用内小窗，小窗偏好平滑映射为保持播放） */
export function resolveStorySubRouteCoverAction(
  mode: string,
  coveringRouteName: string,
  isActivelyPlaying: boolean,
  isUserPaused: boolean
): 'pause_and_resume_on_return' | 'keep_playing' | 'pause_no_resume' {
  if (coveringRouteName === '' || isMediaDestinationRouteName(coveringRouteName)) {
    return 'pause_no_resume';
  }
  if (!isActivelyPlaying || isUserPaused) {
    return 'pause_no_resume';
  }
  const norm: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(mode);
  if (norm === PLAYER_SUB_ROUTE_PLAY_KEEP || norm === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
    return 'keep_playing';
  }
  return 'pause_and_resume_on_return';
}
