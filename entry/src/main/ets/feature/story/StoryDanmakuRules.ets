/**
 * Story 竖屏连刷「纯净沉浸模式弹幕显示」纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 默认保持既有纯净模式隐藏弹幕体验（storyPureShowDanmaku = false），开启后在纯净沉浸模式保留弹幕飘屏；
 * - 统一收口 DanmakuOverlay 挂载条件、启用条件、底部避让距离、底弹幕过滤与纯净态暂停顶栏弹幕快捷切换状态机；
 * - 独立抽离自 StoryPage.ets，避免超大型页面文件膨胀。
 */

export const STORY_PURE_SHOW_DANMAKU_DEFAULT: boolean = false;

export interface StoryDanmakuVisibilityInput {
  isCurrentSlide: boolean;
  storyDanmakuOn: boolean;
  pureImmersiveMode: boolean;
  storyPureShowDanmaku: boolean;
  heroPopFrozen: boolean;
  danmakuCount: number;
}

export interface StoryDanmakuEnabledInput {
  storyDanmakuOn: boolean;
  pureImmersiveMode: boolean;
  storyPureShowDanmaku: boolean;
  isBuffering: boolean;
  playError: string;
}

export interface StoryPureDanmakuToggleResult {
  nextStoryDanmakuOn: boolean;
  nextStoryPureShowDanmaku: boolean;
  shouldEnsureLoad: boolean;
  toastText: string;
}

/**
 * 判断 Story 当前视频是否应挂载 DanmakuOverlay：
 * - 非当前页、竖屏弹幕关闭、转场冻结或无弹幕数据时不挂载；
 * - 纯净沉浸模式下仅在用户开启 `storyPureShowDanmaku` 时保留挂载，避免进出纯净态无谓重建画布。
 */
export function storyShouldRenderDanmakuOverlay(input: StoryDanmakuVisibilityInput): boolean {
  if (!input.isCurrentSlide || !input.storyDanmakuOn || input.heroPopFrozen || input.danmakuCount <= 0) {
    return false;
  }
  if (input.pureImmersiveMode && !input.storyPureShowDanmaku) {
    return false;
  }
  return true;
}

/**
 * 判断 DanmakuOverlay 的运行启用态（传给 `dmEnabled`）：
 * 同步校验竖屏弹幕总开关、纯净模式允许显示开关、非缓冲且无报错。
 */
export function storyIsDanmakuOverlayEnabled(input: StoryDanmakuEnabledInput): boolean {
  if (!input.storyDanmakuOn || input.isBuffering || input.playError !== '') {
    return false;
  }
  if (input.pureImmersiveMode && !input.storyPureShowDanmaku) {
    return false;
  }
  return true;
}

/** 判断 Story 纯净沉浸模式下弹幕当前是否处于实际可见激活态（驱动暂停顶栏弹幕胶囊高亮）。 */
export function storyIsPureDanmakuEffectivelyOn(
  storyDanmakuOn: boolean,
  storyPureShowDanmaku: boolean
): boolean {
  return storyDanmakuOn && storyPureShowDanmaku;
}

/**
 * 解析用户在 Story 纯净沉浸模式暂停顶栏点击弹幕快捷开关时的原子状态迁移：
 * - 当前纯净态弹幕已显示 -> 仅关闭 `storyPureShowDanmaku`，完整保留退出纯净后的 `storyDanmakuOn` 偏好；
 * - 当前纯净态弹幕未显示 -> 同步开启 `storyPureShowDanmaku` 与 `storyDanmakuOn` 并触发当前进度分片拉取。
 */
export function storyResolvePureDanmakuToggle(
  storyDanmakuOn: boolean,
  storyPureShowDanmaku: boolean
): StoryPureDanmakuToggleResult {
  const currentlyVisible: boolean = storyIsPureDanmakuEffectivelyOn(storyDanmakuOn, storyPureShowDanmaku);
  if (currentlyVisible) {
    return {
      nextStoryDanmakuOn: storyDanmakuOn,
      nextStoryPureShowDanmaku: false,
      shouldEnsureLoad: false,
      toastText: '纯净模式已隐藏弹幕'
    };
  }
  return {
    nextStoryDanmakuOn: true,
    nextStoryPureShowDanmaku: true,
    shouldEnsureLoad: true,
    toastText: '已开启纯净模式弹幕'
  };
}

/**
 * 判断 Story 弹幕层是否应屏蔽底部弹幕：
 * - 非纯净模式底部被作者/标题/进度条占据，固定屏蔽底部弹幕防遮挡；
 * - 纯净沉浸模式底栏完全隐藏，改回遵循用户全局 `blockBottom` 屏蔽偏好。
 */
export function storyShouldBlockBottomDanmaku(
  pureImmersiveMode: boolean,
  prefBlockBottom: boolean
): boolean {
  if (!pureImmersiveMode) {
    return true;
  }
  return prefBlockBottom;
}

/**
 * 计算 Story 弹幕层底部安全避让距离（vp）：
 * - 纯净沉浸模式下贴合底部手势条安全区；若同时保留了纯净模式底部进度条，额外抬升至进度条上方防遮挡；
 * - 若同时启用了 CC / AI 字幕与「底部弹幕自动避让字幕」，自动为字幕留出安全高度，杜绝底部弹幕与字幕叠字。
 */
export function storyComputeDanmakuBottomAvoidVp(
  pureImmersiveMode: boolean,
  bottomInset: number,
  subtitleTrackActive: boolean,
  bottomAvoidSub: boolean,
  pureProgressBarReserveVp: number = 0
): number {
  const safeBottom: number = Number.isFinite(bottomInset) && bottomInset > 0 ? bottomInset : 0;
  if (!pureImmersiveMode) {
    return 10;
  }
  const subPad: number = (subtitleTrackActive && bottomAvoidSub) ? 64 : 16;
  const barFloor: number = (Number.isFinite(pureProgressBarReserveVp) && pureProgressBarReserveVp > 0)
    ? (pureProgressBarReserveVp + 6)
    : 0;
  return Math.max(10, Math.min(140, Math.round(Math.max(safeBottom + subPad, barFloor))));
}
