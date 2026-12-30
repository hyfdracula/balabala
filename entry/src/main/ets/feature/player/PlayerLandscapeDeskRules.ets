/**
 * 手机横放（支架/桌面鼠标操作）方向保持、横屏全屏评论侧栏几何与播控进度刷帧节流纯逻辑规则
 * （零 HarmonyOS SDK 依赖，支持 Node 回归单元测试）：
 * 1. 进入播放页/直播间时记录是否原本已处于直板横屏态（`enteredFromLandscape`）：
 *    直板机横放进视频绝不强行切回竖屏（含竖屏视频及关闭横屏自动全屏设置时），平滑保持横屏播放；
 * 2. 退出播放页/直播间或从横屏全屏跳转二级页时，若满足横屏保持条件，改走无强制旋竖释放
 *    （恢复系统受控自动旋转而非下发 `USER_ROTATION_PORTRAIT`），彻底消除手机平放横置时
 *    被强制旋竖后因系统旋转惯性永久卡死竖屏的痛点；
 * 3. 提供横屏全屏侧边评论栏准入判断、宽度/剩余舞台宽度计算与返回键优先级仲裁；
 * 4. 精细化 `onTimeUpdate` -> `@State currentMs` 刷帧节流，消除控制栏隐藏期间高频脏刷 25K 行宿主组件。
 */

export type PlayerLandscapeFsBackAction =
  | 'close_comment_drawer'
  | 'pop_preserve_landscape'
  | 'exit_fullscreen_to_portrait';

export interface PlayerLandscapeAppearInput {
  enteredFromLandscape: boolean;
  canAutoRotate: boolean;
  isFullscreen: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
}

export interface PlayerLandscapePageExitInput {
  winW: number;
  winH: number;
  enteredFromLandscape: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  isSystemRotationLocked: boolean;
  autoRotatePlayer: boolean;
  lockNonPlayerPortrait?: boolean;
}

export interface PlayerLandscapeFsBackInput {
  isFullscreen: boolean;
  fsCommentDrawerOpen: boolean;
  enteredFromLandscape: boolean;
  winW: number;
  winH: number;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  fromStoryLandscapeFs: boolean;
}

export interface PlayerFsCommentDrawerCapInput {
  isFullscreen: boolean;
  winW: number;
  winH: number;
  isLive: boolean;
  hideVideoComments: boolean;
  videoCollapsed: boolean;
  audioOnlyMode: boolean;
}

export interface PlayerUiProgressSyncGapInput {
  isDraggingSlider: boolean;
  controlsVisible: boolean;
  hiddenBottomProgressVisible: boolean;
  audioOnlyMode: boolean;
  longPressBoosting: boolean;
  hasProgressDependentSheetOpen: boolean;
}

export const FS_COMMENT_DRAWER_MIN_WIDTH_VP: number = 300;
export const FS_COMMENT_DRAWER_MAX_WIDTH_VP: number = 420;
export const FS_COMMENT_MIN_STAGE_WIDTH_VP: number = 320;
export const FS_COMMENT_MIN_LANDSCAPE_WIN_W_VP: number = 640;

/** 判定进入播放页/直播间前直板机/外屏窗口是否已处于自然横屏态（如支架横放鼠标操控场景）。 */
export function playerDetectEnteredFromLandscape(
  winW: number,
  winH: number,
  isLargeScreen: boolean,
  isMultiWindow: boolean
): boolean {
  if (isLargeScreen || isMultiWindow) {
    return false;
  }
  if (!Number.isFinite(winW) || !Number.isFinite(winH) || winW <= 0 || winH <= 0) {
    return false;
  }
  return winW > winH;
}

/**
 * 判定 `aboutToAppear` 时直板机/外屏是否应直接落地横屏全屏而不触发强制竖屏：
 * - 窗口本已横置（`enteredFromLandscape === true`）时无条件保留横屏全屏（覆盖关闭自动旋转与竖屏视频），
 *   彻底杜绝「手机横放点进视频瞬间被强制旋回竖屏」。
 */
export function playerShouldEnterLandscapeFsOnAppear(input: PlayerLandscapeAppearInput): boolean {
  if (input.isFullscreen || input.isLargeScreen || input.isMultiWindow) {
    return false;
  }
  return input.enteredFromLandscape;
}

/**
 * 判定离开播放页/直播间（`aboutToDisappear` / 直接返回上级 / 横屏跳转 UP 主页或搜索）时，
 * 是否应保持当前横屏而非下发 `USER_ROTATION_PORTRAIT` 强转竖屏：
 * - 大屏/多窗交由系统自由旋转，始终返回 true；
 * - 直板机当前处于横屏（`winW > winH`）且满足以下任一条件时返回 true：
 *   1. 本次原本就是从横屏态进入播放页（`enteredFromLandscape === true`）；
 *   2. 系统未开启旋转锁定且开启了自动旋转（设备当前物理横放，恢复 `AUTO_ROTATION_UNSPECIFIED` 即自然维持横屏，
 *      若用户随后竖拿手机也会立刻顺滑回正，彻底消除 `USER_ROTATION_PORTRAIT` 引发的横放卡死竖屏惯性）。
 * - 仅当竖屏进入且系统锁定旋转（手动点全屏横置）时返回 false，维持原有自动旋回竖屏体验。
 */
export function playerShouldPreserveLandscapeOnPageExit(input: PlayerLandscapePageExitInput): boolean {
  if (input.isLargeScreen || input.isMultiWindow) {
    return true;
  }
  if (input.lockNonPlayerPortrait === true) {
    return false;
  }
  const isNowLandscape: boolean = Number.isFinite(input.winW) && Number.isFinite(input.winH) &&
    input.winW > 0 && input.winH > 0 && input.winW > input.winH;
  if (!isNowLandscape) {
    return false;
  }
  if (input.enteredFromLandscape) {
    return true;
  }
  return !input.isSystemRotationLocked && input.autoRotatePlayer;
}

/**
 * 仲裁全屏态按下返回键（顶栏返回按钮 / 系统侧滑 / 鼠标右键或 Esc）的行为优先级：
 * 1. 若横屏侧边评论栏已展开，优先收起评论栏；
 * 2. 若由 Story 横屏全屏进入，走原有 `exit_fullscreen_to_portrait` 交由 Story 返回桥处理；
 * 3. 若直板机从横屏态进入播放页且当前仍处于横屏全屏，直接保横屏退回上一页（`pop_preserve_landscape`），
 *    避免「先强制旋回竖屏详情页 -> 再按一次返回主页仍卡在竖屏」的双重中断；
 * 4. 其余常规竖屏进入的全屏场景维持既有 `exit_fullscreen_to_portrait` 退回竖屏详情页。
 */
export function playerResolveLandscapeFsBackAction(input: PlayerLandscapeFsBackInput): PlayerLandscapeFsBackAction {
  if (input.fsCommentDrawerOpen) {
    return 'close_comment_drawer';
  }
  if (input.fromStoryLandscapeFs) {
    return 'exit_fullscreen_to_portrait';
  }
  const isNowLandscape: boolean = Number.isFinite(input.winW) && Number.isFinite(input.winH) &&
    input.winW > 0 && input.winH > 0 && input.winW > input.winH;
  if (input.isFullscreen && input.enteredFromLandscape && isNowLandscape && !input.isLargeScreen && !input.isMultiWindow) {
    return 'pop_preserve_landscape';
  }
  return 'exit_fullscreen_to_portrait';
}

/** 判定当前视口是否允许展示「横屏全屏评论侧栏」入口与面板（覆盖直板横屏及大屏全屏）。 */
export function playerCanOpenFsCommentDrawer(input: PlayerFsCommentDrawerCapInput): boolean {
  if (!input.isFullscreen || input.isLive || input.hideVideoComments || input.videoCollapsed || input.audioOnlyMode) {
    return false;
  }
  if (!Number.isFinite(input.winW) || !Number.isFinite(input.winH) || input.winW <= 0 || input.winH <= 0) {
    return false;
  }
  return input.winW > input.winH && input.winW >= FS_COMMENT_MIN_LANDSCAPE_WIN_W_VP;
}

/** 计算横屏全屏右侧评论栏宽度（兼顾阅读舒适与左侧视频舞台完整无裁切）。 */
export function geoFsCommentDrawerWidth(winW: number): number {
  if (!Number.isFinite(winW) || winW < FS_COMMENT_MIN_LANDSCAPE_WIN_W_VP) {
    return 0;
  }
  const maxByStage: number = Math.max(260, Math.floor(winW - FS_COMMENT_MIN_STAGE_WIDTH_VP));
  const preferred: number = Math.round(winW * 0.42);
  const clamped: number = Math.max(FS_COMMENT_DRAWER_MIN_WIDTH_VP, Math.min(FS_COMMENT_DRAWER_MAX_WIDTH_VP, preferred));
  return Math.min(clamped, maxByStage);
}

/** 计算横屏全屏评论栏展开时左侧视频舞台逻辑宽度。 */
export function geoFsCommentStageWidth(winW: number, drawerW: number): number {
  const safeW: number = Number.isFinite(winW) && winW > 100 ? winW : 840;
  const safeDrawer: number = Number.isFinite(drawerW) && drawerW > 0 ? Math.floor(drawerW) : 0;
  return Math.max(240, Math.floor(safeW - safeDrawer));
}

/**
 * 计算 `PlayerPage.onTimeUpdate` 写回 `@State currentMs` 的最小节流间隔（毫秒）：
 * - 返回 `-1` 表示当前屏幕上无任何依赖 `currentMs` 的可见 UI（控制栏隐藏、底部极细进度线关闭、
 *   非纯音频、无弹幕列表/空降提交弹窗），直接跳过 `@State currentMs` 写入，零根组件重绘；
 * - 仅底部极细进度线可见时降频至 `500ms`（2Hz，单像素级别变化肉眼无差，减半 XComponent 上方 UI 脏刷）；
 * - 控制栏可见或纯音频态按 `150ms`/`250ms` 节流，消除旧版 `minGapMs = 0`（10Hz）持续脏刷 25K 行宿主树。
 */
export function resolvePlayerUiProgressSyncGapMs(input: PlayerUiProgressSyncGapInput): number {
  if (input.isDraggingSlider) {
    return -1;
  }
  if (input.audioOnlyMode) {
    return input.controlsVisible ? 200 : 500;
  }
  if (!input.controlsVisible) {
    if (input.hasProgressDependentSheetOpen) {
      return 500;
    }
    if (!input.hiddenBottomProgressVisible) {
      return -1;
    }
    return input.longPressBoosting ? 1000 : 500;
  }
  if (input.longPressBoosting) {
    return 500;
  }
  return 150;
}

/**
 * 长按临时倍速快进期间延迟磁盘进度落盘、云端心跳与跨页 AppStorage 接续广播：
 * - 2x/3x 下每 12 媒体秒仅隔 4~6 真实秒即触发一次同步 XML 落盘与 `mineHistoryTick` / `activeContinuePlay` 广播，
 *   易在主线程制造瞬时掉帧尖峰；
 * - 长按松手/取消后立即统一补齐一次，零丢失播放断点且不打断快进渲染。
 */
export function shouldDeferBackgroundSyncDuringLongPress(
  longPressBoosting: boolean,
  backgroundOnly: boolean
): boolean {
  return longPressBoosting && !backgroundOnly;
}
