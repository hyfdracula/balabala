/**
 * 系统画中画（PiPWindow）生命周期仲裁纯规则模块（零鸿蒙 SDK 依赖，可直接在 Node 单测全量覆盖）。
 *
 * 解决的核心缺陷（#593）：
 * 1. 播放中退后台自动拉起系统画中画后，用户点击桌面应用图标（而非点击画中画还原按钮）返回应用时，
 *    HarmonyOS WMS 仅触发 onForeground 而不下发 ABOUT_TO_RESTORE / STOPPED，系统画中画持续悬停覆盖播放页；
 * 2. 此时侧滑返回首页并切入应用内小窗（InAppPipOverlay）或直接退页时，若仅调 teardownStandbyPiP()
 *    而不停止已激活的系统画中画，底层 AVPlayer 会热换绑至应用内小窗 Surface，导致原系统画中画沦为
 *    无画面的黑屏占位窗，与正常播放的应用内小窗形成「双窗并存」。
 */

export const SYSTEM_PIP_STATE_IDLE: number = 0;
export const SYSTEM_PIP_STATE_ABOUT_TO_START: number = 1;
export const SYSTEM_PIP_STATE_STARTED: number = 2;
export const SYSTEM_PIP_STATE_ABOUT_TO_STOP: number = 3;
export const SYSTEM_PIP_STATE_STOPPED: number = 4;
export const SYSTEM_PIP_STATE_ABOUT_TO_RESTORE: number = 5;
export const SYSTEM_PIP_STATE_ERROR: number = 6;

/** 从桌面图标回到前景后，礼让原生 panelActionRestore 回调的短暂宽限窗口（ms） */
export const SYSTEM_PIP_FG_AUTO_STOP_DELAY_MS: number = 180;

/** 前台自动收拢系统画中画完成后，延后重新登记退后台自动画中画的错峰时长（ms） */
export const SYSTEM_PIP_REARM_AFTER_FG_STOP_DELAY_MS: number = 120;

/** 在 ABOUT_TO_START 阶段遭遇 1300012 状态异常时，等待进入 STARTED 后补停的上限时长（ms） */
export const SYSTEM_PIP_STOP_RETRY_WAIT_MS: number = 260;

/**
 * 调用 ctrl.stopPiP() 或处于 ABOUT_TO_STOP 后，等待 WMS 完成异步动画、ResetExtController 与
 * DestroyPictureInPictureWindow（含 Delete pip mode id）并派发 STOPPED 信号的上限时长（ms）。
 * API 26 模拟器实测：ctrl.stopPiP() Promise 在 OnPrepareClosePiPSession（~3ms）即提前 resolve，
 * 而 WMS 真正执行 ResetExtController 约在 +315ms、DoDestroy/Delete pip mode id 约在 +670~710ms。
 */
export const SYSTEM_PIP_STOP_SETTLE_WAIT_MS: number = 900;

export type SystemPipTeardownMode = 'stop_active' | 'teardown_standby' | 'none';
export type SystemPipForegroundAction = 'none' | 'defer_until_pip_settled' | 'schedule_auto_stop';

export interface SystemPipTeardownInput {
  pipActive: boolean;
  pipRestoring: boolean;
  pipStopping: boolean;
  lifecycleState: number;
  hasStandbyController: boolean;
}

export interface SystemPipForegroundInput {
  hostAlive: boolean;
  appInBackground: boolean;
  pipActive: boolean;
  pipRestoring: boolean;
  pipStopping: boolean;
  lifecycleState: number;
}

export interface HeroPopToMiniWindowInput {
  heroEnabled: boolean;
  isFullscreen: boolean;
  enteringPip: boolean;
  systemPipLiveOrTransitioning: boolean;
}

export interface SystemPipStoppedPauseInput {
  appInBackground: boolean;
  wasRestoring: boolean;
  stoppedByApp: boolean;
  state: number;
  reason: string;
  bgPlayEnabled: boolean;
  audioOnlyActive: boolean;
  remoteCastActive: boolean;
}

/**
 * 判断系统画中画当前是否处于活跃、起窗中、还原中或关闭收束态。
 * 只要命中该状态，移交 AVPlayer / 切换 Surface / 退出页面前必须调用 stopPiP() 等其彻底销毁。
 */
export function isSystemPipLiveOrTransitioningState(
  pipActive: boolean,
  pipRestoring: boolean,
  pipStopping: boolean,
  lifecycleState: number
): boolean {
  if (pipActive || pipRestoring || pipStopping) {
    return true;
  }
  return lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_START ||
    lifecycleState === SYSTEM_PIP_STATE_STARTED ||
    lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_STOP ||
    lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_RESTORE;
}

/**
 * 决策页面离开、移交应用内小窗、切 VR 或切纯音频时的系统画中画清理模式：
 * - 系统画中画已激活或正在状态转换：必须走 stop_active（调用并等待 stopPiP）；
 * - 仅存在未激活的自动画中画预备控制器：走 teardown_standby；
 * - 无控制器残留：none。
 */
export function resolveSystemPipTeardownMode(input: SystemPipTeardownInput): SystemPipTeardownMode {
  if (isSystemPipLiveOrTransitioningState(
    input.pipActive,
    input.pipRestoring,
    input.pipStopping,
    input.lifecycleState
  )) {
    return 'stop_active';
  }
  if (input.hasStandbyController) {
    return 'teardown_standby';
  }
  return 'none';
}

/**
 * 决策应用从后台返回前台（onForeground）时，当前视频宿主（PlayerPage / InAppPipOverlay）
 * 对活跃系统画中画的处置策略：
 * - 若系统已下发 ABOUT_TO_RESTORE 或正在 stopPiP 收束：返回 defer_until_pip_settled，绝不重复调 stopPiP；
 * - 若系统画中画仍活跃且未还原（典型场景：用户点击桌面应用图标而非画中画还原钮回到应用）：
 *   返回 schedule_auto_stop，经短暂礼让窗口后主动调用 stopPiP 收拢悬停的系统浮窗并还原宿主播放界面；
 * - 其余情况返回 none。
 */
export function resolveSystemPipForegroundAction(input: SystemPipForegroundInput): SystemPipForegroundAction {
  if (!input.hostAlive || input.appInBackground) {
    return 'none';
  }
  if (input.pipRestoring ||
    input.pipStopping ||
    input.lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_STOP ||
    input.lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_RESTORE) {
    return 'defer_until_pip_settled';
  }
  if (input.pipActive ||
    input.lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_START ||
    input.lifecycleState === SYSTEM_PIP_STATE_STARTED) {
    return 'schedule_auto_stop';
  }
  return 'none';
}

/** 宽限定时器到期时再次校验是否仍应执行前台自动关闭系统画中画 */
export function shouldExecuteScheduledForegroundPipStop(input: SystemPipForegroundInput): boolean {
  return resolveSystemPipForegroundAction(input) === 'schedule_auto_stop';
}

/**
 * 判定退回应用内小窗时是否允许执行一镜到底（Hero 冻结帧飞入）转场：
 * 若系统画中画仍存活或正在关闭，原页面 XComponent 尚未稳定归位，应跳过冻结抓帧直接完成小窗切换。
 */
export function shouldAllowHeroPopToMiniWindow(input: HeroPopToMiniWindowInput): boolean {
  return input.heroEnabled &&
    !input.isFullscreen &&
    !input.enteringPip &&
    !input.systemPipLiveOrTransitioning;
}

/** 判定 stopPiP() 抛出异常时是否因处于 ABOUT_TO_START 瞬间而需要等待 STARTED 后补停一次 */
export function shouldRetryStopPipAfterStartError(lifecycleState: number): boolean {
  return lifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_START;
}

/**
 * 判定 ctrl.stopPiP() Promise resolve 后是否仍需等待 WMS 下发 STOPPED/ERROR 终态回调：
 * HarmonyOS WMS 在 OnPrepareClosePiPSession 即提前 resolve stopPiP()，若不等到 STOPPED 就立刻重建
 * 新的 PiPController 或切出应用内小窗，旧窗口 DoDestroy 的 Delete pip mode id 会反删新注册句柄。
 */
export function shouldWaitForPipStoppedSignal(stoppedOk: boolean, lifecycleState: number): boolean {
  return stoppedOk &&
    lifecycleState !== SYSTEM_PIP_STATE_STOPPED &&
    lifecycleState !== SYSTEM_PIP_STATE_ERROR;
}

/**
 * 判定系统画中画收到 STOPPED 回调时是否应暂停底层播放：
 * - 仅在后台且非还原、非应用主动调用 stopPiP（含 requestDelete）关闭时，才响应用户手动关闭/拖删或无后台播放权限的暂停策略；
 * - 应用在前台主动收拢系统画中画或点击还原钮返回播放页时，严禁误暂停视频。
 */
export function shouldPausePlaybackOnSystemPipStopped(input: SystemPipStoppedPauseInput): boolean {
  if (!input.appInBackground || input.wasRestoring || input.stoppedByApp) {
    return false;
  }
  if (input.state !== SYSTEM_PIP_STATE_STOPPED) {
    return false;
  }
  if (input.reason === 'requestDelete' || input.reason === 'panelActionRestore') {
    return false;
  }
  const explicitClose: boolean = input.reason === 'panelActionDelete' || input.reason === 'dragDelete';
  if (explicitClose) {
    return true;
  }
  return !input.bgPlayEnabled && !input.audioOnlyActive && !input.remoteCastActive;
}

/**
 * 判定 PlayerPage.onShown() 触发瞬间 enteringPip 标志应保持的值：
 * 真机日志显示点击桌面图标回前台时 onShown() 常早于 EntryAbility.onForeground() ~7ms 到达，
 * 此时绝不可无条件清零 enteringPip，否则会在系统画中画尚未关闭前误启重力监听与窗口度量重排。
 */
export function resolvePlayerEnteringPipOnShown(
  pipActive: boolean,
  pipRestoring: boolean,
  pipStopping: boolean
): boolean {
  return pipActive && !pipRestoring && !pipStopping;
}

export type SystemPipTemplateMode = 'live' | 'vod';

export interface SystemPipTemplateSpec {
  templateMode: SystemPipTemplateMode;
  useLivePlayPauseControl: boolean;
}

/**
 * 决策 PiPWindow.create 的模板类型与控制组：
 * - 直播流使用 HarmonyOS 原生 VIDEO_LIVE 模板并显式挂载 VIDEO_PLAY_PAUSE 控件组；
 * - 点播/番剧沿用 VIDEO_PLAY 默认模板（内置播放/暂停控件）。
 */
export function resolveSystemPipTemplateSpec(liveStreamMode: boolean): SystemPipTemplateSpec {
  if (liveStreamMode) {
    return {
      templateMode: 'live',
      useLivePlayPauseControl: true
    };
  }
  return {
    templateMode: 'vod',
    useLivePlayPauseControl: false
  };
}

/**
 * 判定已存在的 PiPController 是否需要解绑重建：
 * 只要绑定的 XComponentController、Navigation ID 或点播/直播模板类型任一变化，必须先 stopPiP 再重建。
 */
export function shouldRebindSystemPipController(
  sameXController: boolean,
  prevNavigationId: string,
  nextNavigationId: string,
  prevLiveMode: boolean,
  nextLiveMode: boolean
): boolean {
  return !sameXController || prevNavigationId !== nextNavigationId || prevLiveMode !== nextLiveMode;
}

export interface AutoSystemPipArmInput {
  autoSystemPipOnBackground: boolean;
  hostActive: boolean;
  hostDisposed: boolean;
  popCommitted: boolean;
  openingInAppPip: boolean;
  audioOnlyMode: boolean;
  vrModeActive: boolean;
  directColorSurface: boolean;
  hasAvCtrl: boolean;
  hasSurface: boolean;
  isPlaying: boolean;
}

/**
 * 判定当前播放宿主（点播 / 直播 / 应用内小窗）是否应向系统登记退后台自动画中画：
 * 仅在设置开启、宿主前台活跃、非退出/小窗交接、非纯音频/VR/VPE 非直连表面、底层播放器就绪且播放中时登记。
 */
export function shouldArmAutoSystemPipForHost(input: AutoSystemPipArmInput): boolean {
  return input.autoSystemPipOnBackground &&
    input.hostActive &&
    !input.hostDisposed &&
    !input.popCommitted &&
    !input.openingInAppPip &&
    !input.audioOnlyMode &&
    !input.vrModeActive &&
    input.directColorSurface &&
    input.hasAvCtrl &&
    input.hasSurface &&
    input.isPlaying;
}

export type ManualSystemPipAction =
  | 'start_system_pip'
  | 'toast_audio_only'
  | 'fallback_inapp_pip'
  | 'toast_vpe_unsupported'
  | 'toast_surface_not_ready';

export interface ManualSystemPipActionInput {
  audioOnlyMode: boolean;
  directColorSurface: boolean;
  hasSurface: boolean;
  inAppPipEnabled: boolean;
  canOpenInAppPip: boolean;
}

/**
 * 判定直播间点击「系统画中画」按钮的动作分支：
 * - 纯音频听直播模式先提示恢复画面；
 * - VPE 非直连增强表面优先降级至应用内小窗（未开启时提示切换 AI-HDR 或启用小窗）；
 * - 直连 Surface 未就绪时提示稍后重试；
 * - 其余正常调用 startPiP。
 */
export function resolveManualSystemPipAction(input: ManualSystemPipActionInput): ManualSystemPipAction {
  if (input.audioOnlyMode) {
    return 'toast_audio_only';
  }
  if (!input.directColorSurface) {
    return (input.inAppPipEnabled && input.canOpenInAppPip) ? 'fallback_inapp_pip' : 'toast_vpe_unsupported';
  }
  if (!input.hasSurface) {
    return 'toast_surface_not_ready';
  }
  return 'start_system_pip';
}

/**
 * 判定直播页 NavDestination.onHidden 是否属于应用切后台（而非站内路由压栈/退栈）：
 * 与 PlayerPage 保持同一仲裁契约，防止切后台瞬间 reason 缺省时误拆自动画中画或反之压入子页后残留自动画中画。
 */
export function isLiveHiddenAppBackground(
  reasonIsAppState: boolean,
  reasonIsTransition: boolean,
  avAppInBackground: boolean,
  willHideNavPending: boolean,
  willDisappearPending: boolean,
  stillTopDestination: boolean,
  reasonUndefined: boolean
): boolean {
  return reasonIsAppState ||
    (!reasonIsTransition && avAppInBackground) ||
    (!reasonIsTransition && !willDisappearPending && stillTopDestination) ||
    (reasonUndefined && !willHideNavPending && !willDisappearPending);
}
