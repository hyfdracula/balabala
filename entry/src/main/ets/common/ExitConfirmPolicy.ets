/**
 * 主页侧滑/返回退出确认策略纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - dialog（默认）：沿用原有「退出应用」确认弹框，默认保持既有交互不变；
 * - double_back：首次侧滑/按返回弹出底部轻提示，时间窗口内再次侧滑直接退出（类似官方 App）；
 * - direct：直接退出至后台，不弹框、不提示（兼容原有关闭退出确认弹框行为）。
 */
export type ExitConfirmMode = 'dialog' | 'double_back' | 'direct';

export const EXIT_CONFIRM_DIALOG: ExitConfirmMode = 'dialog';
export const EXIT_CONFIRM_DOUBLE_BACK: ExitConfirmMode = 'double_back';
export const EXIT_CONFIRM_DIRECT: ExitConfirmMode = 'direct';

export const DOUBLE_BACK_EXIT_WINDOW_MS: number = 2000;
export const DOUBLE_BACK_EXIT_TOAST_TEXT: string = '再滑一次退出 BalaBala';

export type RootExitAction = 'dialog' | 'toast_warn' | 'exit_now';

export interface RootExitDecision {
  action: RootExitAction;
  nextLastBackAt: number;
}

/**
 * 归一化退出确认模式，并向后兼容旧版布尔项 `exitConfirmDialog`：
 * - 显式合法枚举优先保留；
 * - 缺省或非法值时，旧版 `true -> dialog`、`false -> direct`，确保升级后不重置老用户选择。
 */
export function normalizeExitConfirmMode(
  rawMode: string | undefined | null,
  legacyConfirmDialog: boolean = true
): ExitConfirmMode {
  if (rawMode === EXIT_CONFIRM_DIALOG || rawMode === EXIT_CONFIRM_DOUBLE_BACK || rawMode === EXIT_CONFIRM_DIRECT) {
    return rawMode;
  }
  return legacyConfirmDialog ? EXIT_CONFIRM_DIALOG : EXIT_CONFIRM_DIRECT;
}

/**
 * 评估根页侧滑/按返回时的退出动作：
 * - dialog：始终弹确认弹框并清空二次侧滑时间戳；
 * - direct：直接放行退出并清空时间戳；
 * - double_back：距上次根页侧滑在窗口期内（且时钟未回拨）直接退出，否则触发首次轻提示并记录时间戳。
 */
export function evaluateRootBackExit(
  mode: ExitConfirmMode,
  nowMs: number,
  lastBackAtMs: number,
  windowMs: number = DOUBLE_BACK_EXIT_WINDOW_MS
): RootExitDecision {
  if (mode === EXIT_CONFIRM_DIRECT) {
    return { action: 'exit_now', nextLastBackAt: 0 };
  }
  if (mode === EXIT_CONFIRM_DOUBLE_BACK) {
    const safeWindow: number = windowMs > 0 ? windowMs : DOUBLE_BACK_EXIT_WINDOW_MS;
    if (lastBackAtMs > 0 && nowMs >= lastBackAtMs && (nowMs - lastBackAtMs) <= safeWindow) {
      return { action: 'exit_now', nextLastBackAt: 0 };
    }
    return { action: 'toast_warn', nextLastBackAt: nowMs > 0 ? nowMs : 1 };
  }
  return { action: 'dialog', nextLastBackAt: 0 };
}

export function exitConfirmModeShortLabel(mode: ExitConfirmMode): string {
  if (mode === EXIT_CONFIRM_DOUBLE_BACK) {
    return '两次侧滑退出';
  }
  if (mode === EXIT_CONFIRM_DIRECT) {
    return '直接退出';
  }
  return '确认弹框';
}

export function exitConfirmModeSubtitle(mode: ExitConfirmMode): string {
  if (mode === EXIT_CONFIRM_DOUBLE_BACK) {
    return '首次侧滑/按返回轻提示，2 秒内再次侧滑直接退出';
  }
  if (mode === EXIT_CONFIRM_DIRECT) {
    return '在主页侧滑/按返回不提示，直接退出至后台';
  }
  return '在主页侧滑/按返回弹出「退出应用」确认弹框';
}

export function exitConfirmModeToastFeedback(mode: ExitConfirmMode): string {
  if (mode === EXIT_CONFIRM_DOUBLE_BACK) {
    return '已切换为「连续两次侧滑退出」';
  }
  if (mode === EXIT_CONFIRM_DIRECT) {
    return '已关闭退出确认，侧滑/按返回将直接退出';
  }
  return '已切换为「确认弹框」退出确认';
}

export type RootSubViewBackAction =
  | 'none'
  | 'reset_home_zone'
  | 'reset_dyn_up'
  | 'reset_listen_playlist_detail'
  | 'reset_listen_source_detail';

export interface RootSubViewBackInput {
  curTab: number;
  homeActiveTab: string;
  homeZoneTid: number;
  dynSelectedMid: number;
  listenActiveSub: string;
  listenPlaylistDetailOpen: boolean;
  listenSourceDetailOpen?: boolean;
}

/**
 * 统一仲裁根外壳各主标签内部钻取子视图的系统侧滑返回 / 键盘返回优先级：
 * 1) 首页「分区」频道处于具体分区或内嵌热门/排行/影视子流（`homeZoneTid !== 0`）时，优先退回分区总览广场（`0`）；
 * 2) 动态页查看单个 UP 主动态（`dynSelectedMid > 0`）时，优先退回全部动态；
 * 3) 「听 → 歌单」处于具体收藏夹或自建歌单曲目详情（`listenPlaylistDetailOpen === true`）时，优先退回歌单总览；
 * 4) 「听 → 来源」处于具体 UP 主投稿详情（`listenSourceDetailOpen === true`）时，优先退回来源总览。
 */
export function resolveRootSubViewBackAction(input: RootSubViewBackInput): RootSubViewBackAction {
  if (
    input.curTab === 0 &&
    input.homeActiveTab === 'zone' &&
    Number.isFinite(input.homeZoneTid) &&
    Math.floor(input.homeZoneTid) !== 0
  ) {
    return 'reset_home_zone';
  }
  if (input.curTab === 1 && Number.isFinite(input.dynSelectedMid) && input.dynSelectedMid > 0) {
    return 'reset_dyn_up';
  }
  if (input.curTab === 3 && input.listenActiveSub === 'playlist' && input.listenPlaylistDetailOpen) {
    return 'reset_listen_playlist_detail';
  }
  if (input.curTab === 3 && input.listenActiveSub === 'sources' && input.listenSourceDetailOpen === true) {
    return 'reset_listen_source_detail';
  }
  return 'none';
}
