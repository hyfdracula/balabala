import { computeVideoRenderBox, VideoRenderBox } from '../../core/player/PlaybackTransport';
import { ResolvedPlayerControlSlots } from './PlayerControlLayout';
import { geoIsPortraitVideo } from './PlayerLayoutGeometry';

/**
 * 横竖屏全屏双向切换规则与定位纯函数（零鸿蒙 SDK 依赖，可直接在 Node 回归单测）：
 * - 统一收口 Story 竖屏连刷横屏视频下方「全屏播放」胶囊显示/定位条件；
 * - 统一收口 PlayerPage 会话级横屏全屏 <-> 竖屏全屏切换资格、覆盖策略与中区下滑手势仲裁；
 * - 提供轻量级 Story <-> 横屏全屏进度接力桥（StoryFsReturnBridge），带 15 秒过期防呆避免脏数据串台。
 */

export type PlayerFsOrientationOverride = 'none' | 'landscape' | 'portrait';

export type PlayerCenterFsSwipeAction =
  'none' | 'enter_fullscreen' | 'exit_fullscreen' | 'to_portrait_fullscreen' | 'to_landscape_fullscreen';

export interface PlayerFsOrientResolveInput {
  fromRotation: boolean;
  targetFullscreen: boolean;
  sessionOverride: PlayerFsOrientationOverride;
  cfgFullscreenOrientation: string;
  isPortraitVideo: boolean;
}

export interface PlayerFsOrientSwitchCapInput {
  isFullscreen: boolean;
  isLive: boolean;
  multiWindow: boolean;
  nearSquare: boolean;
  largeScreen: boolean;
  winW: number;
  winH: number;
  videoW: number;
  videoH: number;
}

export interface PlayerPortraitToLandscapePillInput {
  switchEnabled: boolean;
  isFullscreen: boolean;
  isPortraitFullscreen: boolean;
  isLive: boolean;
  audioOnlyMode: boolean;
  controlsVisible: boolean;
  screenLocked: boolean;
  canSwitchOrientation: boolean;
  videoW: number;
  videoH: number;
  fsFloatingPanelOpen?: boolean;
  layoutAdjustOpen?: boolean;
}

export interface PlayerControlBarOrientSwitchInput {
  switchEnabled: boolean;
  isFullscreen: boolean;
  isLandscapeFullscreen: boolean;
  isPortraitFullscreen: boolean;
  isLive: boolean;
  canSwitchOrientation: boolean;
  videoW: number;
  videoH: number;
  fsFloatingPanelOpen?: boolean;
  layoutAdjustOpen?: boolean;
}

export interface StoryLandscapeFsBtnInput {
  switchEnabled: boolean;
  videoW: number;
  videoH: number;
  stageW: number;
  stageH: number;
  pureImmersiveMode: boolean;
  commentSheetOpen: boolean;
  heroActive: boolean;
  heroPopFrozen: boolean;
  playError: string;
}

export interface StoryLandscapeFsBtnPosInput {
  stageW: number;
  stageH: number;
  renderH: number;
  shiftUpVp: number;
  topInset: number;
  bottomInset: number;
  aspectMode: string;
  vrActive: boolean;
  compactViewport: boolean;
  ultraShortViewport: boolean;
  hasBottomNotice?: boolean;
}

export interface PlayerPortraitFsBtnPosInput {
  stageW: number;
  stageH: number;
  videoW: number;
  videoH: number;
  aspectMode: string;
  topPadVp: number;
  bottomReserveVp: number;
}

export interface PlayerCenterFsSwipeInput {
  isFullscreen: boolean;
  isLandscapeFullscreen: boolean;
  isPortraitFullscreen: boolean;
  isPortraitVideo: boolean;
  canSwitchOrientation: boolean;
  centerSwipeMode: string;
  swipeDownPortraitOn: boolean;
  offsetY: number;
  thresholdVp?: number;
}

export interface PlayerCenterFsSwipeOutcome {
  action: PlayerCenterFsSwipeAction;
  isDown: boolean;
  armed: boolean;
  hudText: string;
}

export interface StoryFsReturnPayload {
  bvid: string;
  cid: number;
  posMs: number;
  wasPlaying: boolean;
  savedAtMs: number;
}

export const STORY_FS_RETURN_TTL_MS: number = 15000;
export const VERTICAL_FS_PILL_HEIGHT_VP: number = 34;
export const VERTICAL_LANDSCAPE_FS_BTN_DEFAULT: boolean = true;

/** 判定视频是否为横向画面（与 `geoIsPortraitVideo` 的 1.05 比例阈值严格对称）。 */
export function playerIsLandscapeVideo(videoW: number, videoH: number): boolean {
  if (!Number.isFinite(videoW) || !Number.isFinite(videoH) || videoW <= 0 || videoH <= 0) {
    return false;
  }
  return videoW > videoH * 1.05;
}

/**
 * 计算本次全屏目标是否应使用竖屏全屏：
 * 1. 物理横屏自动旋转触发进入全屏时恒走横屏全屏；
 * 2. 会话级手动方向覆盖（`landscape` / `portrait`）优先生效，不污染全局 `fullscreenOrientation` 设置；
 * 3. 无会话覆盖时严格沿用既有 `cfg.fullscreenOrientation` + `isPortraitVideo` 判定。
 */
export function playerResolveEffectivePortraitFs(input: PlayerFsOrientResolveInput): boolean {
  if (input.fromRotation && input.targetFullscreen) {
    return false;
  }
  if (input.sessionOverride === 'portrait') {
    return true;
  }
  if (input.sessionOverride === 'landscape') {
    return false;
  }
  if (input.cfgFullscreenOrientation === 'portrait') {
    return true;
  }
  if (input.cfgFullscreenOrientation === 'landscape') {
    return false;
  }
  return input.isPortraitVideo;
}

/**
 * 判断当前窗口形态是否支持全屏内横/竖屏双向切换：
 * - 多窗/悬浮窗、近方形折叠屏内屏、直播页均不支持强转方向；
 * - 大屏平板/2in1 仅在当前竖屏全屏观看非竖屏视频时允许切横屏全屏（不对已横屏平板/PC 强制锁竖屏）；
 * - 直板手机与折叠外屏全屏态始终支持横屏全屏 -> 竖屏全屏，且竖屏全屏观看非竖屏视频时支持切回横屏全屏。
 */
export function playerCanSwitchFsOrientation(input: PlayerFsOrientSwitchCapInput): boolean {
  if (!input.isFullscreen || input.isLive || input.multiWindow || input.nearSquare) {
    return false;
  }
  const isNowLandscape: boolean = input.winW > input.winH && input.winH > 0;
  const isPortVideo: boolean = geoIsPortraitVideo(input.videoW, input.videoH);
  if (input.largeScreen) {
    return !isNowLandscape && !isPortVideo;
  }
  if (isNowLandscape) {
    return true;
  }
  return !isPortVideo;
}

/** 播放页竖屏全屏观看横屏视频时，是否在视频正下方显示「横屏全屏」胶囊按钮。 */
export function playerCanShowPortraitToLandscapePill(input: PlayerPortraitToLandscapePillInput): boolean {
  if (!input.switchEnabled || !input.isFullscreen || !input.isPortraitFullscreen) {
    return false;
  }
  if (input.isLive || input.audioOnlyMode || !input.controlsVisible || input.screenLocked) {
    return false;
  }
  if (input.fsFloatingPanelOpen === true || input.layoutAdjustOpen === true) {
    return false;
  }
  if (!input.canSwitchOrientation) {
    return false;
  }
  return playerIsLandscapeVideo(input.videoW, input.videoH);
}

/** 播放页全屏控制栏是否显示「切竖屏 / 切横屏」快捷按钮。 */
export function playerCanShowControlBarOrientSwitch(input: PlayerControlBarOrientSwitchInput): boolean {
  if (!input.switchEnabled || !input.isFullscreen || input.isLive || !input.canSwitchOrientation) {
    return false;
  }
  if (input.isLandscapeFullscreen) {
    return true;
  }
  if (input.isPortraitFullscreen) {
    return !geoIsPortraitVideo(input.videoW, input.videoH);
  }
  return false;
}

/** 统计全屏底栏额外功能胶囊数量（配合 `playerShouldShowOrientBtnLabel` 防止底栏挤压溢出）。 */
export function playerCountBottomExtraPills(slots: ResolvedPlayerControlSlots): number {
  return (slots.bottomMergedDanmaku || slots.bottomSendDmOnly ? 1 : 0) +
    (slots.bottomQuality ? 1 : 0) +
    (slots.bottomSpeed ? 1 : 0) +
    (slots.bottomSubtitle ? 1 : 0) +
    (slots.bottomAspect ? 1 : 0) +
    (slots.bottomCast ? 1 : 0) +
    (slots.bottomScreenshot ? 1 : 0);
}

/**
 * 全屏底栏横/竖屏切换按钮是否展开文字标签（「竖屏」/「横屏」）：
 * - 当同时展示选集（含上一P/下一P + 选集胶囊）或底栏功能胶囊达到 5 项及以上或舞台宽度不足 780vp 时，
 *   自动收敛为紧凑图标圆钮，彻底避免把最右侧退出全屏按钮挤出屏幕边缘。
 */
export function playerShouldShowOrientBtnLabel(
  isLandscapeFullscreen: boolean,
  stageW: number,
  hasEpisodeSwitch: boolean,
  bottomExtraCount: number
): boolean {
  if (!isLandscapeFullscreen || hasEpisodeSwitch) {
    return false;
  }
  if (!Number.isFinite(stageW) || stageW < 780) {
    return false;
  }
  return bottomExtraCount <= 4;
}

/** Story 竖屏连刷「更多操作」抽屉内是否展示一键「全屏播放」入口（仅当前为横屏视频时显示，含平板/外屏兜底）。 */
export function storyCanShowMoreLandscapeFsAction(
  hasValidVideo: boolean,
  videoW: number,
  videoH: number
): boolean {
  if (!hasValidVideo) {
    return false;
  }
  return playerIsLandscapeVideo(videoW, videoH);
}

/** Story 竖屏连刷播放横屏视频时，是否显示居中「全屏播放」胶囊按钮（受独立开关 verticalLandscapeFsBtn 控制，默认开启）。 */
export function storyShouldShowLandscapeFsBtn(input: StoryLandscapeFsBtnInput): boolean {
  if (!input.switchEnabled) {
    return false;
  }
  if (input.pureImmersiveMode || input.commentSheetOpen || input.heroActive || input.heroPopFrozen) {
    return false;
  }
  if (input.playError !== '') {
    return false;
  }
  if (!Number.isFinite(input.stageW) || !Number.isFinite(input.stageH) || input.stageH <= input.stageW) {
    return false;
  }
  return playerIsLandscapeVideo(input.videoW, input.videoH);
}

/**
 * 计算 Story 竖屏连刷中「全屏播放」胶囊的纵向坐标（vp）：
 * - 默认紧贴居中横屏视频底边下方 16vp，与官方竖屏容器全屏按钮视觉落位对齐；
 * - 自动受顶部安全区 + 顶栏高度与底部作者/标题/进度区双重夹逼，在紧凑屏、填满拉伸或 VR 模式下绝不遮挡底栏；
 * - 若视口极矮导致上下安全区间不足以容纳按钮，返回 -1 主动退让隐藏。
 */
export function storyComputeLandscapeFsBtnTopY(input: StoryLandscapeFsBtnPosInput): number {
  const stageH: number = Number.isFinite(input.stageH) && input.stageH > 100 ? input.stageH : 844;
  const topInset: number = Number.isFinite(input.topInset) && input.topInset >= 0 ? input.topInset : 0;
  const bottomInset: number = Number.isFinite(input.bottomInset) && input.bottomInset >= 0 ? input.bottomInset : 0;
  const pillH: number = VERTICAL_FS_PILL_HEIGHT_VP;
  const minTopY: number = topInset + 56;
  const noticeExtra: number = input.hasBottomNotice === true ? 24 : 0;
  const bottomReserve: number = (input.ultraShortViewport
    ? (bottomInset + 108)
    : (input.compactViewport ? (bottomInset + 138) : (bottomInset + 178))) + noticeExtra;
  const maxTopY: number = stageH - bottomReserve - pillH;
  if (maxTopY < minTopY) {
    return -1;
  }
  const fullHeightMode: boolean = input.aspectMode === 'fill' || input.aspectMode === 'stretch' || input.vrActive;
  if (fullHeightMode || !Number.isFinite(input.renderH) || input.renderH <= 0) {
    return Math.round(maxTopY);
  }
  const shiftUp: number = Number.isFinite(input.shiftUpVp) && input.shiftUpVp > 0 ? input.shiftUpVp : 0;
  const videoBottomY: number = (stageH + input.renderH) * 0.5 - shiftUp;
  const idealY: number = videoBottomY + 16;
  return Math.round(Math.max(minTopY, Math.min(maxTopY, idealY)));
}

/**
 * 计算 PlayerPage 竖屏全屏观看横屏视频时，视频底边下方「横屏全屏」胶囊纵向坐标（vp）：
 * - 默认紧贴视频渲染框底边下方 18vp；
 * - 自动避让顶部控制栏与底部双行控制栏，极矮视口空间不足返回 -1。
 */
export function playerComputePortraitFsLandscapeBtnTopY(input: PlayerPortraitFsBtnPosInput): number {
  const stageW: number = Number.isFinite(input.stageW) && input.stageW > 100 ? input.stageW : 390;
  const stageH: number = Number.isFinite(input.stageH) && input.stageH > 100 ? input.stageH : 844;
  const pillH: number = VERTICAL_FS_PILL_HEIGHT_VP;
  const minTopY: number = Math.max(56, input.topPadVp + 52);
  const maxTopY: number = stageH - Math.max(96, input.bottomReserveVp) - pillH;
  if (maxTopY < minTopY) {
    return -1;
  }
  if (input.aspectMode === 'fill' || input.aspectMode === 'stretch') {
    return Math.round(maxTopY);
  }
  const box: VideoRenderBox = computeVideoRenderBox(stageW, stageH, input.videoW, input.videoH, input.aspectMode);
  const videoBottomY: number = (stageH + box.h) * 0.5;
  const idealY: number = videoBottomY + 18;
  return Math.round(Math.max(minTopY, Math.min(maxTopY, idealY)));
}

/**
 * 播放页中区竖滑进退/切换全屏纯函数状态机：
 * - `swipeDownPortraitOn === false`（默认）：与既有中区竖滑进退全屏逻辑完全一致，零行为变更；
 * - `swipeDownPortraitOn === true`：
 *   1. 横屏全屏中区下滑 -> 切换为竖屏全屏（保留 `down_enter_up_exit` 的上滑退出全屏兼容）；
 *   2. 竖屏全屏中区下滑（或 `down_enter_up_exit` 上滑）-> 退出全屏；
 *   3. 竖屏全屏（非竖屏视频 + `up_enter` 模式）中区上滑 -> 切回横屏全屏，形成两段式自然闭环。
 */
export function playerResolveCenterFsSwipeIntent(input: PlayerCenterFsSwipeInput): PlayerCenterFsSwipeOutcome {
  const threshold: number = input.thresholdVp !== undefined && input.thresholdVp > 0 ? input.thresholdVp : 48;
  const mode: string = input.centerSwipeMode;
  const dy: number = Number.isFinite(input.offsetY) ? input.offsetY : 0;

  if (!input.swipeDownPortraitOn) {
    if (mode === 'off') {
      return { action: 'none', isDown: false, armed: false, hudText: '' };
    }
    if (!input.isFullscreen) {
      const expectDown: boolean = mode === 'down_enter' || mode === 'down_enter_up_exit';
      const dist: number = expectDown ? dy : -dy;
      const armed: boolean = dist >= threshold;
      const hudText: string = armed
        ? '松手进入全屏（拉回取消）'
        : (dist > 8 ? (expectDown ? '继续下滑进入全屏' : '继续上滑进入全屏') : '已取消进入全屏');
      return {
        action: armed ? 'enter_fullscreen' : 'none',
        isDown: expectDown,
        armed: armed,
        hudText: hudText
      };
    }
    const expectDown: boolean = mode !== 'down_enter_up_exit';
    const dist: number = expectDown ? dy : -dy;
    const armed: boolean = dist >= threshold;
    const hudText: string = armed
      ? '松手退出全屏（拉回取消）'
      : (dist > 8 ? (expectDown ? '继续下滑退出全屏' : '继续上滑退出全屏') : '已取消退出全屏');
    return {
      action: armed ? 'exit_fullscreen' : 'none',
      isDown: expectDown,
      armed: armed,
      hudText: hudText
    };
  }

  // 非全屏态保持原中区进全屏设置不变
  if (!input.isFullscreen) {
    if (mode === 'off') {
      return { action: 'none', isDown: false, armed: false, hudText: '' };
    }
    const expectDown: boolean = mode === 'down_enter' || mode === 'down_enter_up_exit';
    const dist: number = expectDown ? dy : -dy;
    const armed: boolean = dist >= threshold;
    const hudText: string = armed
      ? '松手进入全屏（拉回取消）'
      : (dist > 8 ? (expectDown ? '继续下滑进入全屏' : '继续上滑进入全屏') : '已取消进入全屏');
    return {
      action: armed ? 'enter_fullscreen' : 'none',
      isDown: expectDown,
      armed: armed,
      hudText: hudText
    };
  }

  // 横屏全屏：下拉切换为竖屏全屏（若配置为 down_enter_up_exit，保留上滑退出全屏）
  if (input.isLandscapeFullscreen && input.canSwitchOrientation) {
    if (mode === 'down_enter_up_exit' && dy < 0) {
      const distUp: number = -dy;
      const armedUp: boolean = distUp >= threshold;
      return {
        action: armedUp ? 'exit_fullscreen' : 'none',
        isDown: false,
        armed: armedUp,
        hudText: armedUp
          ? '松手退出全屏（拉回取消）'
          : (distUp > 8 ? '继续上滑退出全屏' : '已取消退出全屏')
      };
    }
    const distDown: number = dy;
    const armedDown: boolean = distDown >= threshold;
    return {
      action: armedDown ? 'to_portrait_fullscreen' : 'none',
      isDown: true,
      armed: armedDown,
      hudText: armedDown
        ? '松手切换竖屏全屏（拉回取消）'
        : (distDown > 8 ? '继续下滑切换竖屏全屏' : '已取消切换竖屏全屏')
    };
  }

  // 竖屏全屏：up_enter 模式下向上滑切回横屏全屏，向下滑退出全屏
  if (input.isPortraitFullscreen) {
    if (mode === 'up_enter' && dy < 0 && input.canSwitchOrientation && !input.isPortraitVideo) {
      const distUp: number = -dy;
      const armedUp: boolean = distUp >= threshold;
      return {
        action: armedUp ? 'to_landscape_fullscreen' : 'none',
        isDown: false,
        armed: armedUp,
        hudText: armedUp
          ? '松手切换横屏全屏（拉回取消）'
          : (distUp > 8 ? '继续上滑切换横屏全屏' : '已取消切换横屏全屏')
      };
    }
    const expectDown: boolean = mode !== 'down_enter_up_exit';
    const dist: number = expectDown ? dy : -dy;
    const armed: boolean = dist >= threshold;
    return {
      action: armed ? 'exit_fullscreen' : 'none',
      isDown: expectDown,
      armed: armed,
      hudText: armed
        ? '松手退出全屏（拉回取消）'
        : (dist > 8 ? (expectDown ? '继续下滑退出全屏' : '继续上滑退出全屏') : '已取消退出全屏')
    };
  }

  // 兜底（如大屏/多窗不支持切换方向时仍允许正常退出全屏）
  if (mode === 'off') {
    return { action: 'none', isDown: false, armed: false, hudText: '' };
  }
  const expectDown: boolean = mode !== 'down_enter_up_exit';
  const dist: number = expectDown ? dy : -dy;
  const armed: boolean = dist >= threshold;
  return {
    action: armed ? 'exit_fullscreen' : 'none',
    isDown: expectDown,
    armed: armed,
    hudText: armed
      ? '松手退出全屏（拉回取消）'
      : (dist > 8 ? (expectDown ? '继续下滑退出全屏' : '继续上滑退出全屏') : '已取消退出全屏')
  };
}

/**
 * Story「全屏播放」进入横屏全屏后，退出/切回竖屏返回 Story 时的轻量级进度同步桥。
 * 一次性消费 + 15 秒有效期防呆，避免异常中断残留脏进度。
 */
export class StoryFsReturnBridge {
  private static pending: StoryFsReturnPayload | null = null;

  static setPending(bvid: string, cid: number, posMs: number, wasPlaying: boolean, nowMs: number = Date.now()): void {
    const cleanBv: string = bvid.trim();
    if (cleanBv === '') {
      StoryFsReturnBridge.pending = null;
      return;
    }
    StoryFsReturnBridge.pending = {
      bvid: cleanBv,
      cid: Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0,
      posMs: Number.isFinite(posMs) && posMs > 0 ? Math.floor(posMs) : 0,
      wasPlaying: wasPlaying,
      savedAtMs: nowMs
    };
  }

  static consumeFor(bvid: string, nowMs: number = Date.now()): StoryFsReturnPayload | null {
    const cur: StoryFsReturnPayload | null = StoryFsReturnBridge.pending;
    if (cur === null) {
      return null;
    }
    if (nowMs - cur.savedAtMs > STORY_FS_RETURN_TTL_MS) {
      StoryFsReturnBridge.pending = null;
      return null;
    }
    if (cur.bvid !== bvid.trim()) {
      return null;
    }
    StoryFsReturnBridge.pending = null;
    return cur;
  }

  static clear(): void {
    StoryFsReturnBridge.pending = null;
  }
}
