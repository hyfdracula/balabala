/**
 * 鸿蒙智慧多窗横向悬浮窗（横屏小窗）纯逻辑决策与单飞归并协调器（零 SDK 依赖，支持 Node 回归单测）：
 * - 配合 `module.json5` 中的 `preferMultiWindowOrientation: "landscape_auto"`，
 *   仅在横屏全屏播放时开启 `enableLandscapeMultiWindow()`，在退出全屏、竖屏视频全屏或离开播放页时关闭 `disableLandscapeMultiWindow()`；
 * - 平板与折叠屏展开态支持 9:16 / 3:4 / 3:2 多档悬浮窗比例及无级缩放，在已处于悬浮窗/分屏或自由多窗时，
 *   若此前未开启过横向小窗则不主动调用 `enableLandscapeMultiWindow()`，防止系统强切为 16:9 横向小窗并在返回时
 *   调用 `disableLandscapeMultiWindow()` 将悬浮窗强制重置为最小比例（#807）；
 * - 单飞串行归并（Single-Flight Coalescing）消除快速连点全屏/退全屏或切集时的异步竞态，确保窗口管理器状态严格收敛至最新意图。
 */
export function shouldEnableLandscapeMultiWindow(
  fullscreen: boolean,
  portraitFullscreen: boolean
): boolean {
  return fullscreen && !portraitFullscreen;
}

export interface LandscapeMultiWindowWindowState {
  /** 当前主窗口是否处于悬浮窗模式（WindowStatusType.FLOATING） */
  isFloatingWindow: boolean;
  /** 当前主窗口是否处于分屏模式（WindowStatusType.SPLIT_SCREEN） */
  isSplitScreenWindow: boolean;
  /** 当前主窗口是否处于桌面最大化模式（WindowStatusType.MAXIMIZE） */
  isMaximizedWindow: boolean;
  /** 当前主窗口是否处于自由窗口模式（电脑模式 / 自由多窗，isInFreeWindowMode） */
  isFreeWindowMode: boolean;
  /** 当前设备形态是否为大屏（平板 / 2in1 / 车机 / 折叠屏展开态） */
  isLargeScreen: boolean;
}

export interface LandscapeMultiWindowPolicyInput extends LandscapeMultiWindowWindowState {
  /** 当前是否处于播放全屏态 */
  fullscreen: boolean;
  /** 当前全屏是否为竖屏全屏 */
  portraitFullscreen: boolean;
  /** 当前协调器是否已实际开启（或在途开启）横向多窗 */
  currentlyEnabledOrPending: boolean;
}

/**
 * 综合设备形态与当前窗口模式，裁决是否应启用横向智慧多窗：
 * - 非全屏或竖屏全屏恒返回 `false`；
 * - 自由窗口模式（电脑模式 / 自由多窗）或桌面最大化态恒返回 `false`；
 * - 平板与折叠屏展开态在已处于悬浮窗或分屏态且此前未开启过横向小窗时返回 `false`，完整保留用户既有悬浮窗比例与尺寸（#807）；
 * - 若此前由全屏播放已开启横向小窗后切入 16:9 悬浮窗（`currentlyEnabledOrPending === true`），全屏期间保持开启直至退出全屏；
 * - 直板机、折叠屏外屏（仅单一竖向浮窗比例 3:4.575）以及所有设备的全屏态（`FULL_SCREEN`）完整保留 #546 行为。
 */
export function resolveLandscapeMultiWindowTarget(input: LandscapeMultiWindowPolicyInput): boolean {
  if (!shouldEnableLandscapeMultiWindow(input.fullscreen, input.portraitFullscreen)) {
    return false;
  }
  if (input.isFreeWindowMode || input.isMaximizedWindow) {
    return false;
  }
  if (input.isLargeScreen &&
    (input.isFloatingWindow || input.isSplitScreenWindow) &&
    !input.currentlyEnabledOrPending) {
    return false;
  }
  return true;
}

/**
 * 判定是否允许将 `force=true` 透传至协调器执行强制 IPC：
 * - 当目标为关闭且此前从未开启过横向多窗时，禁止在折叠屏开合等路径强制补发冗余的 `disableLandscapeMultiWindow()`，
 *   避免系统重置平板/展开态既有悬浮窗比例。
 */
export function shouldForceLandscapeMultiWindowSync(
  wantEnable: boolean,
  requestedForce: boolean,
  currentlyEnabledOrPending: boolean
): boolean {
  if (!requestedForce) {
    return false;
  }
  return wantEnable || currentlyEnabledOrPending;
}

/**
 * 判定是否必须暂缓 `disableLandscapeMultiWindow()` 的真实下发，避免系统重置已记忆的悬浮窗/分屏布局：
 * - 自由窗口模式（电脑模式 / 自由多窗）或桌面最大化态恒暂缓，与禁止开启的判定保持对称；
 * - 平板/折叠屏展开等大屏在悬浮窗/分屏下暂缓，完整保留用户手工调整后的窗口尺寸与比例；
 * - 直板机、折叠外屏窄悬浮窗不暂缓，保留 #546 退出横屏全屏后自动切回竖向小窗的行为；
 * - 退出横屏全屏、离页、切 Story 或折叠开合收敛时若仍处于上述窗口态，待窗口回到全屏后再补发关闭。
 */
export function shouldDeferLandscapeMultiWindowDisable(input: LandscapeMultiWindowWindowState): boolean {
  if (input.isFreeWindowMode || input.isMaximizedWindow) {
    return true;
  }
  return input.isLargeScreen && (input.isFloatingWindow || input.isSplitScreenWindow);
}

export class LandscapeMultiWindowCoordinator {
  private desired: boolean = false;
  private applied: boolean = false;
  private draining: boolean = false;
  private pendingForce: boolean = false;
  private epoch: number = 0;
  private activeDrain: Promise<void> | null = null;

  wantEnabled(): boolean {
    return this.desired;
  }

  isApplied(): boolean {
    return this.applied;
  }

  /** 判断当前是否已实际开启横向多窗，或正处于开启 IPC 在途态 */
  isEnabledOrDrainingEnable(): boolean {
    return this.applied || (this.draining && this.desired);
  }

  setDesired(want: boolean): void {
    this.desired = want;
  }

  /** 窗口实例变更时重置已应用态并隔离旧窗口在途请求，保留当前意图供新窗口重刷 */
  markWindowChanged(): void {
    this.epoch += 1;
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  /** 窗口卸载时清空目标意图与运行态 */
  reset(): void {
    this.epoch += 1;
    this.desired = false;
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  sync(applyFn: (wantEnabled: boolean) => Promise<boolean>, force: boolean = false): Promise<void> {
    if (force) {
      this.pendingForce = true;
    }
    if (this.draining && this.activeDrain !== null) {
      return this.activeDrain;
    }
    if (!this.pendingForce && this.desired === this.applied) {
      return Promise.resolve();
    }
    this.draining = true;
    const myEpoch: number = this.epoch;
    const run = async (): Promise<void> => {
      try {
        while (this.epoch === myEpoch) {
          const want: boolean = this.desired;
          const mustApply: boolean = this.pendingForce || want !== this.applied;
          if (!mustApply) {
            break;
          }
          this.pendingForce = false;
          let ok: boolean = false;
          try {
            ok = await applyFn(want);
          } catch (_e) {
            ok = false;
          }
          if (!ok) {
            break;
          }
          if (this.epoch === myEpoch) {
            this.applied = want;
          }
        }
      } finally {
        if (this.epoch === myEpoch) {
          this.draining = false;
          this.activeDrain = null;
        }
      }
    };
    this.activeDrain = run();
    return this.activeDrain;
  }
}
