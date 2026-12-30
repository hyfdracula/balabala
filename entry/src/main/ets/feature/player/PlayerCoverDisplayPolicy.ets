/**
 * 播放页封面显示与视频首帧直显策略纯逻辑模块（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认开启（`playerShowCover = true`），100% 保持老用户既有的封面占位、卡片一镜到底飞入与页内切集封面滑出动效；
 * - 关闭后（`playerShowCover = false`），在普通点播/番剧/离线播放页、Story 竖屏连刷与直播间中跳过静态封面占位
 *   （同时跳过卡片封面飞行与页内切换封面叠层），并配合原生 AVPlayer `showFirstFrameOnPrepare` 在准备阶段直接解码呈现
 *   视频画面第一帧，解决封面比例异常、加载错位或观感割裂问题；
 * - 纯音频「听视频模式」（`audioOnlyMode = true`）本身无视频轨道，独立保留专辑视觉样式不受此开关影响。
 */

export const PLAYER_SHOW_COVER_DEFAULT: boolean = true;

export function normalizePlayerShowCover(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_SHOW_COVER_DEFAULT;
}

export interface PlayerStageCoverDecisionInput {
  playerShowCover: boolean | undefined | null;
  firstFrameReady: boolean;
  heroPopFrozen: boolean;
  audioOnlyMode: boolean;
  hasCoverSrc: boolean;
}

/**
 * 判定点播/番剧/离线播放页舞台底层是否应渲染静态封面占位图：
 * - 纯音频听视频模式或无有效封面地址时恒返回 `false`；
 * - 关闭「播放页显示封面」后恒返回 `false`，直接显露底层视频 Surface（准备完成即呈现视频首帧）；
 * - 默认开启时维持原有契约：仅在首帧未出或一镜到底退场冻结期间占位。
 */
export function shouldRenderPlayerStageCover(input: PlayerStageCoverDecisionInput): boolean {
  if (input.audioOnlyMode || !input.hasCoverSrc) {
    return false;
  }
  if (!normalizePlayerShowCover(input.playerShowCover)) {
    return false;
  }
  return !input.firstFrameReady || input.heroPopFrozen;
}

/**
 * 判定点播播放页进/退卡片一镜到底封面飞行过渡是否启用：
 * - 关闭「播放页显示封面」时自动跳过卡片封面飞入/飞出，改走标准页级过渡并首帧直挂视频 Surface，
 *   避免封面在舞台上放大闪现（应用内悬浮小窗实播帧缩放归位不受影响）。
 */
export function shouldAllowPlayerCoverHeroTransition(
  heroEnabled: boolean,
  playerShowCover: boolean | undefined | null
): boolean {
  return heroEnabled === true && normalizePlayerShowCover(playerShowCover);
}

/** 判定点播播放页内切换推荐/上一视频时是否渲染离场/飞升封面叠加层 */
export function shouldAllowPlayerInPlaceCoverAnim(
  playerShowCover: boolean | undefined | null
): boolean {
  return normalizePlayerShowCover(playerShowCover);
}

/**
 * 判定 Story 竖屏连刷从视频卡片进入/退出时是否启用卡片封面展开过渡：
 * 需同时满足全局一镜到底开启、Story 卡片过渡开启且「播放页显示封面」未关闭。
 */
export function shouldAllowStoryCoverHeroTransition(
  heroEnabled: boolean,
  storyCardHeroOn: boolean,
  playerShowCover: boolean | undefined | null
): boolean {
  return heroEnabled === true && storyCardHeroOn === true && normalizePlayerShowCover(playerShowCover);
}

export interface StorySlideCoverDecisionInput {
  playerShowCover: boolean | undefined | null;
  frameVisible: boolean;
  heroPopFrozen: boolean;
  isCurrentSlide: boolean;
  hasPlayError: boolean;
  maskedByCardHeroFlyer: boolean;
  hasCoverSrc: boolean;
}

/** 判定 Story 竖屏连刷单条滑页是否渲染静态封面占位图 */
export function shouldRenderStorySlideCover(input: StorySlideCoverDecisionInput): boolean {
  if (!input.hasCoverSrc || input.maskedByCardHeroFlyer) {
    return false;
  }
  if (!normalizePlayerShowCover(input.playerShowCover)) {
    return false;
  }
  return !input.frameVisible || input.heroPopFrozen || (input.isCurrentSlide && input.hasPlayError);
}

export interface LiveStageCoverDecisionInput {
  playerShowCover: boolean | undefined | null;
  firstFrameReady: boolean;
  audioOnlyMode: boolean;
  hasRoomCover: boolean;
}

/** 判定直播间首帧前是否渲染房间封面底图 */
export function shouldRenderLiveStageCover(input: LiveStageCoverDecisionInput): boolean {
  if (input.audioOnlyMode || !input.hasRoomCover) {
    return false;
  }
  if (!normalizePlayerShowCover(input.playerShowCover)) {
    return false;
  }
  return !input.firstFrameReady;
}

export interface ShowFirstFrameOnPrepareInput {
  pureAudioStream: boolean;
  isLiveStream: boolean;
  pendingSeekMs: number;
  autoPlayNextPrepare: boolean;
  playerShowCover: boolean | undefined | null;
}

/**
 * 决策原生 AVPlayer `PlaybackStrategy.showFirstFrameOnPrepare`：
 * - 纯音频流恒返回 `false`；
 * - 直播流与从片头起播（`pendingSeekMs <= 1500`）恒返回 `true`，覆盖 DASH、直链 MP4 与本地离线 `fd://` 文件；
 * - 存在断点续播定位（`pendingSeekMs > 1500`）时：
 *   - 自动起播场景保持 `false`，避免起播前先闪 00:00 画面再跳至续播点；
 *   - 非自动起播且已关闭「播放页显示封面」时返回 `true`，确保准备完毕即刻出画不黑屏，随后由 prepared 态 seek 对齐续播帧。
 */
export function resolveShowFirstFrameOnPrepare(input: ShowFirstFrameOnPrepareInput): boolean {
  if (input.pureAudioStream) {
    return false;
  }
  if (input.isLiveStream) {
    return true;
  }
  const safeSeekMs: number = Number.isFinite(input.pendingSeekMs) && input.pendingSeekMs > 0
    ? input.pendingSeekMs
    : 0;
  if (safeSeekMs <= 1500) {
    return true;
  }
  return !input.autoPlayNextPrepare && !normalizePlayerShowCover(input.playerShowCover);
}

export function formatPlayerShowCoverStatusLabel(enabled: boolean): string {
  return enabled ? '显示（默认）' : '首帧直显';
}

export function formatPlayerShowCoverSubtitle(simpleMode: boolean): string {
  if (simpleMode) {
    return '开启后（默认）在出画前与等待播放时显示封面；关闭后不显示封面，直接显示视频画面第一帧';
  }
  return '开启后（默认）在首帧出画前及等待手动播放时显示封面；关闭后跳过封面占位与封面过渡，直接显示视频画面第一帧（覆盖普通播放页、Story 竖屏连刷与直播间）';
}

export function formatAutoPlayOnEnterSubtitle(playerShowCover: boolean): string {
  return normalizePlayerShowCover(playerShowCover)
    ? '关闭后进入视频、番剧或离线缓存默认停留在封面，单击播放画面任意处即可开始播放（直播间在下方独立控制）'
    : '关闭后进入视频、番剧或离线缓存默认停留在视频首帧，单击播放画面任意处即可开始播放（直播间在下方独立控制）';
}

export function formatPlayerShowCoverToast(nextOn: boolean, immediate: boolean): string {
  if (nextOn) {
    return immediate
      ? '已恢复播放页封面显示'
      : '已开启播放页封面显示，恢复默认封面占位与过渡';
  }
  return immediate
    ? '已关闭播放页封面，将直接显示视频首帧画面'
    : '已关闭播放页封面显示，进入播放页将直接显示视频画面第一帧';
}

export function formatStoryMoreShowCoverSubtitle(playerShowCover: boolean): string {
  return normalizePlayerShowCover(playerShowCover)
    ? '开启后首帧前显示封面，关闭后直接显示视频第一帧'
    : '已关闭封面占位，直接呈现视频画面第一帧';
}
