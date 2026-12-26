/**
 * Story 竖屏连刷点击手势与纯净沉浸模式策略纯逻辑模块（零 HarmonyOS SDK / PrefsStore 依赖，支持 Node 单测直跑）：
 * - 严格遵守「新旧体验并存原则」：默认 `classic` 保持既有「单击暂停 / 双击点赞飘心」交互；
 * - 新增 `pure_toggle` 类官方单手模式：单击画面任意处进入/退出纯净沉浸模式、双击画面暂停/继续播放，
 *   彻底解决大屏单手够不到右上角眼睛按钮、双指长按无法单手操作的问题；
 * - 统一收口舞台单击/双击状态机、中央播放键双击防误触冷却、纯净态顶栏与中央暂停图标显隐、
 *   顶部眼睛按钮可隐藏门槛以及设置页/更多面板/轻提示文案。
 */

export type StoryTapMode = 'classic' | 'pure_toggle';

export const STORY_TAP_MODE_DEFAULT: StoryTapMode = 'classic';
export const STORY_TAP_MODES: StoryTapMode[] = ['classic', 'pure_toggle'];
export const STORY_TAP_DOUBLE_WINDOW_MS: number = 220;
/**
 * 类官方模式双击识别窗口（320ms）：
 * HarmonyOS 原生双击间隔（Up1->Down2 约 200~300ms）叠加第二次按压时长，Up1->Up2 常落在 240~300ms，
 * 320ms 窗口既对齐原生 TapGesture(count: 2) 手感，又彻底避免大屏单手慢速双击被拆成两次单击误切纯净态。
 */
export const STORY_PURE_TAP_DOUBLE_WINDOW_MS: number = 320;
export const STORY_RESUME_GUARD_MS: number = 320;
export const STORY_PURE_PAUSED_HINT_TEXT: string = '已暂停 · 双击继续，单击退出纯净';

export type StoryStageTapAction =
  | 'toggle_lock_hint'
  | 'ignore'
  | 'retry_error'
  | 'resume_immediate'
  | 'double_like'
  | 'double_toggle_play_pause'
  | 'arm_single_tap';

export type StorySingleTapTimerAction =
  | 'retry_error'
  | 'toggle_play_pause'
  | 'toggle_pure_immersive';

export interface StoryStageTapInput {
  tapMode: string;
  screenLocked: boolean;
  twoFingerBlocked: boolean;
  playError: string;
  isPlaying: boolean;
  firstFrameReady: boolean;
  isBuffering: boolean;
  hasPendingSingleTap: boolean;
  nowMs: number;
  lastResumeTapMs: number;
  lastCenterOrbResumeMs: number;
}

/** 规范化 Story 点击手势模式（缺失或非法值回落默认 classic） */
export function normalizeStoryTapMode(raw: Object | string | undefined | null): StoryTapMode {
  return raw === 'pure_toggle' ? 'pure_toggle' : STORY_TAP_MODE_DEFAULT;
}

/** 返回当前模式下的单双击仲裁窗口（ms）：classic 维持 220ms 原手感，pure_toggle 为 320ms 防单手双击误判 */
export function storyTapDoubleWindowMs(tapMode: string): number {
  return normalizeStoryTapMode(tapMode) === 'pure_toggle'
    ? STORY_PURE_TAP_DOUBLE_WINDOW_MS
    : STORY_TAP_DOUBLE_WINDOW_MS;
}

/**
 * 判断当前是否已具备手势切换纯净沉浸的入口（双指长按或单击纯净模式任意其一）：
 * 仅在至少存在一种手势入口时才允许勾选「隐藏 Story 顶部沉浸按钮」，防止用户失去纯净模式入口。
 */
export function storyHasGestureImmersiveEntry(
  storyTwoFingerImmersive: boolean,
  storyTapMode: string
): boolean {
  return storyTwoFingerImmersive || normalizeStoryTapMode(storyTapMode) === 'pure_toggle';
}

/** 判断 Story 顶栏右上角纯净沉浸眼睛按钮是否应显示 */
export function storyShouldShowTopImmersiveBtn(
  storyTwoFingerImmersive: boolean,
  storyTapMode: string,
  storyHideImmersiveBtn: boolean
): boolean {
  return !(storyHasGestureImmersiveEntry(storyTwoFingerImmersive, storyTapMode) && storyHideImmersiveBtn);
}

/**
 * 判定 Story 顶部控制栏在当前状态下是否可见：
 * - 锁屏态始终隐藏；
 * - 非纯净态或播放报错兜底态始终显示；
 * - 纯净态下：
 *   - `classic` 模式在暂停时浮现顶栏以提供「退出纯净」兜底按钮；
 *   - `pure_toggle` 模式单击任意处即可退出纯净，暂停时保持顶部彻底无遮挡，方便纯净查看定格画面。
 */
export function storyShouldShowTopBar(
  screenLocked: boolean,
  pureImmersiveMode: boolean,
  isPlaying: boolean,
  playError: string,
  storyTapMode: string
): boolean {
  if (screenLocked) {
    return false;
  }
  if (!pureImmersiveMode || playError !== '') {
    return true;
  }
  return normalizeStoryTapMode(storyTapMode) !== 'pure_toggle' && !isPlaying;
}

/**
 * 判定 Story 中央大播放图标是否可见：
 * - `classic` 模式保持既有策略（未锁屏、开启开关、暂停且非缓冲无报错即显示）；
 * - `pure_toggle` 纯净沉浸模式下即使暂停也隐藏中央大播放图标，既保证纯净定格画面零遮挡，
 *   也防止中央按钮拦截用户单击屏幕中央退出纯净或双击续播。
 */
export function storyShouldShowCenterPlayOrb(
  isCurrentSlide: boolean,
  screenLocked: boolean,
  centerPlayBtn: boolean,
  isPlaying: boolean,
  isBuffering: boolean,
  playError: string,
  pureImmersiveMode: boolean,
  storyTapMode: string
): boolean {
  if (!isCurrentSlide || screenLocked || !centerPlayBtn || isPlaying || isBuffering || playError !== '') {
    return false;
  }
  if (pureImmersiveMode && normalizeStoryTapMode(storyTapMode) === 'pure_toggle') {
    return false;
  }
  return true;
}

/** 判定 Story 顶部锁定倍速恢复胶囊是否应被当前纯净/锁屏态抑制 */
export function storyShouldSuppressSpeedLockedPill(
  pureImmersiveMode: boolean,
  screenLocked: boolean,
  isPlaying: boolean,
  storyTapMode: string
): boolean {
  if (screenLocked && isPlaying) {
    return true;
  }
  if (!pureImmersiveMode) {
    return false;
  }
  return isPlaying || normalizeStoryTapMode(storyTapMode) === 'pure_toggle';
}

/**
 * Story 舞台单次点击实时仲裁（配合模式对应单双击窗口区分单击与双击）：
 * - `classic`：暂停态 0ms 立即续播，播放态 220ms 内二次点击触发双击点赞飘心，否则延时执行暂停；
 * - `pure_toggle`：无论播放还是暂停，320ms 内二次点击切换播放/暂停，单次点击进入或退出纯净沉浸模式；
 *   同时通过 `lastCenterOrbResumeMs` 拦截「双击中央播放按钮时首击卸载按钮、次击穿透到底层舞台」导致的误切纯净。
 */
export function storyResolveStageTapAction(input: StoryStageTapInput): StoryStageTapAction {
  if (input.screenLocked) {
    return 'toggle_lock_hint';
  }
  if (input.twoFingerBlocked) {
    return 'ignore';
  }
  if (input.playError !== '') {
    return 'retry_error';
  }
  const mode: StoryTapMode = normalizeStoryTapMode(input.tapMode);
  if (mode === 'pure_toggle') {
    if (input.lastCenterOrbResumeMs > 0 && (input.nowMs - input.lastCenterOrbResumeMs) < STORY_RESUME_GUARD_MS) {
      return 'ignore';
    }
    if (input.hasPendingSingleTap) {
      return 'double_toggle_play_pause';
    }
    return 'arm_single_tap';
  }

  // classic 模式：100% 保持原行为
  if (!input.isPlaying) {
    if (!input.firstFrameReady && input.isBuffering) {
      return 'ignore';
    }
    if (input.lastResumeTapMs > 0 && (input.nowMs - input.lastResumeTapMs) < STORY_RESUME_GUARD_MS) {
      return 'ignore';
    }
    return 'resume_immediate';
  }
  if (input.lastResumeTapMs > 0 && (input.nowMs - input.lastResumeTapMs) < STORY_RESUME_GUARD_MS) {
    return 'ignore';
  }
  if (input.hasPendingSingleTap) {
    return 'double_like';
  }
  return 'arm_single_tap';
}

/** 单击延时器到期时应执行的最终动作 */
export function storyResolveSingleTapTimerAction(
  tapMode: string,
  playError: string
): StorySingleTapTimerAction {
  if (playError !== '') {
    return 'retry_error';
  }
  if (normalizeStoryTapMode(tapMode) === 'pure_toggle') {
    return 'toggle_pure_immersive';
  }
  return 'toggle_play_pause';
}

/** 进入 Story 纯净沉浸模式时的轻提示文案（准确告知当前生效的退出方式） */
export function storyPureModeEnterToast(
  storyTapMode: string,
  storyTwoFingerImmersive: boolean
): string {
  if (normalizeStoryTapMode(storyTapMode) === 'pure_toggle') {
    return storyTwoFingerImmersive
      ? '纯净沉浸模式：单击或双指长按退出，双击暂停/播放'
      : '纯净沉浸模式：单击退出，双击暂停/播放';
  }
  return storyTwoFingerImmersive
    ? '纯净沉浸模式：双指长按、暂停或按返回键退出'
    : '纯净沉浸模式：暂停或按返回键退出';
}

/** 设置页行右侧短标签（精炼防窄屏单字折行） */
export function storyTapModeShortLabel(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? '纯净 / 暂停'
    : '暂停 / 点赞';
}

/** Story 更多抽屉双胶囊按钮文案 */
export function storyTapModeChipLabel(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? '单击纯净 · 双击暂停'
    : '单击暂停 · 双击点赞';
}

/** 设置弹窗选项主标题 */
export function storyTapModeOptionLabel(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? '类官方（单击纯净 / 双击暂停）'
    : '经典（单击暂停 / 双击点赞）';
}

/** 设置弹窗选项说明 */
export function storyTapModeOptionDesc(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? '单手友好：单击画面进入或退出纯净沉浸模式，双击画面暂停或继续播放（右侧按钮仍可随时点赞）'
    : '默认保留原习惯：单击画面暂停或续播，双击画面点赞并触发飘心特效';
}

/** 设置页行副标题 */
export function storyTapModeSettingSubtitle(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? '已启用类官方单手模式：单击画面进入/退出纯净沉浸模式，双击暂停或继续播放（右侧按钮仍可点赞）'
    : '默认保持原习惯：单击画面暂停/续播，双击点赞飘心；可切为类官方「单击纯净 / 双击暂停」单手模式';
}

/** 切换 Story 点击手势后的轻提示 */
export function storyTapModeSwitchToast(mode: string): string {
  return normalizeStoryTapMode(mode) === 'pure_toggle'
    ? 'Story 点击手势：单击进入/退出纯净模式，双击暂停/播放'
    : 'Story 点击手势：单击暂停/播放，双击点赞飘心';
}

/** Story 更多抽屉「纯净沉浸模式」快捷行副标题 */
export function storyMorePureModeSubtitle(
  pureImmersiveMode: boolean,
  storyTapMode: string,
  storyTwoFingerImmersive: boolean
): string {
  const isPureToggle: boolean = normalizeStoryTapMode(storyTapMode) === 'pure_toggle';
  if (pureImmersiveMode) {
    if (isPureToggle) {
      return '当前处于纯净沉浸模式，单击画面或按返回键亦可随时退出';
    }
    return storyTwoFingerImmersive
      ? '当前处于纯净沉浸模式，双指长按、暂停或按返回键亦可退出'
      : '当前处于纯净沉浸模式，暂停或按返回键亦可退出';
  }
  if (isPureToggle) {
    return '隐藏顶底栏与互动按钮；当前亦支持单击画面随时进出纯净模式';
  }
  return storyTwoFingerImmersive
    ? '隐藏顶底栏与互动按钮；亦支持双指长按或下方切换单击纯净手势'
    : '隐藏顶底栏与互动按钮；可在下方「点击手势」开启单手单击纯净';
}

/** 播放设置页「Story 纯净沉浸手势」联动跳转行右侧简短摘要（同步反映单击纯净与双指长按） */
export function storyImmersiveTriggerSummary(
  storyTapMode: string,
  storyTwoFingerImmersive: boolean,
  storyHideImmersiveBtn: boolean
): string {
  const isPureToggle: boolean = normalizeStoryTapMode(storyTapMode) === 'pure_toggle';
  const hasGesture: boolean = storyHasGestureImmersiveEntry(storyTwoFingerImmersive, storyTapMode);
  const btnHidden: boolean = hasGesture && storyHideImmersiveBtn;
  if (isPureToggle && storyTwoFingerImmersive) {
    return btnHidden ? '单击 / 双指' : '单击 + 双指';
  }
  if (isPureToggle) {
    return btnHidden ? '仅单击纯净' : '按钮 + 单击';
  }
  if (storyTwoFingerImmersive) {
    return btnHidden ? '仅双指长按' : '按钮 + 双指长按';
  }
  return '仅顶部按钮';
}

/** 设置页「手势说明」卡片中 Story 沉浸与点击手势摘要 */
export function storyGestureHelpImmersiveSummary(
  storyTapMode: string,
  storyTwoFingerImmersive: boolean,
  storyHideImmersiveBtn: boolean
): string {
  const isPureToggle: boolean = normalizeStoryTapMode(storyTapMode) === 'pure_toggle';
  const hasGesture: boolean = storyHasGestureImmersiveEntry(storyTwoFingerImmersive, storyTapMode);
  const btnHidden: boolean = hasGesture && storyHideImmersiveBtn;
  if (isPureToggle && storyTwoFingerImmersive) {
    return btnHidden
      ? '单击画面 / 双指长按 0.45 秒切换纯净沉浸，双击暂停/播放（已隐藏顶部眼睛按钮）'
      : '单击画面 + 双指长按 0.45 秒 + 顶部按钮三入口并存，双击暂停/播放';
  }
  if (isPureToggle) {
    return btnHidden
      ? '单击画面切换纯净沉浸，双击暂停/播放（已隐藏顶部眼睛按钮，返回键仍可退出）'
      : '单击画面切换纯净沉浸（与顶部眼睛按钮并存），双击暂停/播放';
  }
  if (storyTwoFingerImmersive) {
    return btnHidden
      ? '双指长按 0.45 秒切换纯净沉浸（已隐藏顶部眼睛按钮，暂停/返回键仍可退出）'
      : '顶部沉浸按钮 + 双指长按 0.45 秒并存（单击暂停、双击点赞）';
  }
  return '顶部沉浸按钮切换（默认单击暂停、双击点赞；上方可切类官方单击纯净 / 双击暂停）';
}
