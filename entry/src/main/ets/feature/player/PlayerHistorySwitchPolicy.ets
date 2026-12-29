import { VideoDetailModel } from '../../common/Types';

export const OFFSCREEN_COMMENT_DEFER_MS: number = 380;
export const VISIBLE_COMMENT_AVATAR_PREFETCH_LIMIT: number = 24;
export const OFFSCREEN_COMMENT_AVATAR_PREFETCH_LIMIT: number = 8;
/** 页内切换/返回上一视频时延后 1 帧启动 loadVideoSession 同步重状态清理，避开动画第 0 帧与 35+ @State 突变撞车 */
export const IN_PLACE_SWITCH_SESSION_DEFER_MS: number = 16;
/** 返回上一视频时异步捕获当前实播帧用于平滑滑出的紧上限（ms），超限即回退同步封面零卡滞 */
export const IN_PLACE_SWITCH_SNAP_DEADLINE_MS: number = 24;

export interface PlayerInPlaceSwitchAnimPlan {
  useSpring: boolean;
  durationMs: number;
  visualSettleMs: number;
  fallbackMs: number;
  panelStartOpacity: number;
  panelStartTx: number;
  panelStartTy: number;
  stageOutEndTx: number;
  stageInStartTx: number;
}

/**
 * 计算播放页内切换推荐视频与返回上一视频（popVideoHistory）的零 SaveLayer 纯 GPU 过渡编排：
 * - 灵动档使用 springMotion（不混传 duration 避免被忽略后被短定时器中途斩断），并通过 visualSettleMs 精准收敛不可见尾段；
 * - 信息面板保持 opacity=1.0 纯位移滑入（零整半屏离屏 SaveLayer FBO 分配与暗闪）；
 * - 经典档沿用确定性 duration 贝塞尔曲线，严格尊重全局动画速度与档位。
 */
export function resolvePlayerInPlaceSwitchAnimPlan(
  hasFlyer: boolean,
  isBack: boolean,
  nominalMs: number,
  useSpring: boolean
): PlayerInPlaceSwitchAnimPlan {
  const safeDur: number = Number.isFinite(nominalMs) && nominalMs > 60 ? Math.round(nominalMs) : (hasFlyer ? 330 : 285);
  const visualSettleMs: number = useSpring
    ? Math.max(safeDur, Math.round(safeDur * 1.12))
    : safeDur;
  const fallbackMs: number = visualSettleMs + 160;
  return {
    useSpring: useSpring,
    durationMs: safeDur,
    visualSettleMs: visualSettleMs,
    fallbackMs: fallbackMs,
    panelStartOpacity: 1.0,
    panelStartTx: hasFlyer ? 0 : (isBack ? -24 : 24),
    panelStartTy: hasFlyer ? 20 : 0,
    stageOutEndTx: isBack ? 32 : -26,
    stageInStartTx: isBack ? -18 : 18
  };
}

/** 判定返回上一视频时是否应将 loadVideoSession 的同步重状态清理延后 1 帧，避免与切换动画首帧抢占主线程 */
export function shouldDeferSessionLoadForInPlaceSwitch(
  inPlaceSwitchRunning: boolean,
  reduceMotion: boolean
): boolean {
  return inPlaceSwitchRunning && !reduceMotion;
}

/**
 * 计算页内切换/返回上一视频时重型会话启动（`loadVideoSession`：离线文件探测 + AVPlayer 切换 + 状态清理）的错峰延迟：
 * - 网络预热（`PlayPreloadCache.warmVideo`）在点击/返回第 0ms 立即并行起飞，零首帧等待损失；
 * - 将重型会话绑定避开滑屏过渡的前半程主峰值帧（~150~180ms），杜绝切视频/返回动画中段触发二次 170ms 主线程卡顿与重建。
 */
export function resolveInPlaceSwitchSessionBindDelayMs(
  visualSettleMs: number,
  reduceMotion: boolean
): number {
  if (reduceMotion) {
    return 0;
  }
  const safeSettle: number = Number.isFinite(visualSettleMs) && visualSettleMs > 80 ? Math.round(visualSettleMs) : 285;
  return Math.max(IN_PLACE_SWITCH_SESSION_DEFER_MS, Math.min(300, Math.round(safeSettle * 0.90)));
}

/**
 * 判定返回上一视频（`popVideoHistory`）时是否可把离屏评论区快照恢复（含本地屏蔽过滤与 15+ 评论状态赋值）
 * 延后至切换动画落稳后再提交：
 * - 单栏且目标页签非评论区、无待重开楼中楼抽屉时返回 true；若用户在动画中切至评论页会立刻提前落盘。
 */
export function shouldDeferCommentRestoreForInPlaceSwitch(
  targetTab: string,
  isBottomDual: boolean,
  hasSubSheetToReopen: boolean,
  reduceMotion: boolean
): boolean {
  if (reduceMotion || isBottomDual || hasSubSheetToReopen) {
    return false;
  }
  return targetTab !== 'comments';
}

/** 判定页内切换/返回上一视频时是否应异步捕获当前在播实播帧作为滑出快照（消除实播画面硬切静态封面跳变）。 */
export function shouldCaptureInPlaceSwitchLiveSnap(
  firstFrameReady: boolean,
  audioOnlyMode: boolean,
  hasSurfaceId: boolean,
  reduceMotion: boolean
): boolean {
  return firstFrameReady && !audioOnlyMode && hasSurfaceId && !reduceMotion;
}

/**
 * 计算页内切换/返回上一视频时离场实播帧快照的安全适配模式：
 * - 竖屏/4:3/超宽等与舞台比例存在明显黑边差的视频沿用 ImageFit.Contain（与在播画面像素一致），杜绝首帧比例跳变。
 */
export function resolveInPlaceSwitchOutSnapFit(
  videoW: number,
  videoH: number,
  stageW: number,
  stageH: number,
  fallbackFit: ImageFit
): ImageFit {
  if (!Number.isFinite(videoW) || videoW <= 16 || !Number.isFinite(videoH) || videoH <= 16) {
    return fallbackFit;
  }
  if (!Number.isFinite(stageW) || stageW <= 20 || !Number.isFinite(stageH) || stageH <= 20) {
    return fallbackFit;
  }
  const vidAspect: number = videoW / videoH;
  const stageAspect: number = stageW / stageH;
  const diff: number = Math.max(vidAspect / stageAspect, stageAspect / vidAspect);
  return diff > 1.12 ? ImageFit.Contain : fallbackFit;
}

/** 仅当数组当前非空时才重置为空数组，避免空数组反复赋新引用触发 ArkUI 整树标脏与冗余 ForEachNode 重建。 */
export function shouldResetArrayStateOnSessionSwitch(currentLen: number): boolean {
  return Number.isFinite(currentLen) && currentLen > 0;
}

export interface HistoryDetailReuseInput {
  targetBvid: string;
  restoredAuthoritativeBvid: string;
  currentDetail: VideoDetailModel | null;
  effectiveCid: number;
  desiredPage: number;
  hasRestoredPipSnap: boolean;
  isBangumi: boolean;
}

/**
 * 判定视频详情对象是否为接口返回的完整权威详情（与 `PlayerModels.isAuthoritativeVideoDetail` 语义一致，
 * 零反向模块依赖避免 `AvPlayerController -> PlayerModels -> PrefsStore` 循环初始化）。
 */
function hasAuthoritativeVideoDetailFields(detail: VideoDetailModel | null): boolean {
  if (detail === null) {
    return false;
  }
  return detail.pages.length > 0 ||
    detail.desc !== '' ||
    detail.coinCount > 0 ||
    detail.shareCount > 0;
}

/**
 * 判定从推荐链路返回上一视频（`popVideoHistory`）后，`loadVideoSession` 是否可直接复用已还原的权威详情快照：
 * - 命中时跳过冗余 `/x/web-interface/view` 网络请求与二次 `applyLoadedDetail` 整树重建；
 * - 若后续流地址拉取返回空（如旧 cid 失效），仍保留原有兜底逻辑重新拉取权威详情纠偏 cid。
 */
export function canReuseAuthoritativeDetailOnHistoryPop(input: HistoryDetailReuseInput): boolean {
  if (input.isBangumi || input.hasRestoredPipSnap) {
    return false;
  }
  if (input.targetBvid === '' || input.restoredAuthoritativeBvid !== input.targetBvid) {
    return false;
  }
  if (input.effectiveCid <= 0 || input.desiredPage > 1) {
    return false;
  }
  if (input.currentDetail === null || input.currentDetail.bvid !== input.targetBvid) {
    return false;
  }
  if (input.currentDetail.isBangumi === true) {
    return false;
  }
  return hasAuthoritativeVideoDetailFields(input.currentDetail);
}

/**
 * 计算播放页评论虚拟列表的动态 `cachedCount`：
 * - 用户位于「简介 / 相关 / AI」页签、评论页仅因 `Swiper.cachedCount(1)` 处于离屏保活态时收敛为 `0`，
 *   避免每次连续点击推荐或返回历史视频都在后台同步构建 8+ 条重型评论卡片、TextEffect 与头像解码；
 * - 切入评论页、双栏右栏展示评论或展开全屏评论抽屉时立即恢复完整预渲染窗口，保证滑动跟手零白块。
 */
export function resolveCommentListCachedCount(
  normalCount: number,
  preloadReady: boolean,
  isTabActive: boolean
): number {
  if (!isTabActive) {
    return 0;
  }
  const safeNormal: number = Number.isFinite(normalCount) && normalCount > 0 ? Math.floor(normalCount) : 1;
  return preloadReady ? safeNormal : Math.min(1, safeNormal);
}

/**
 * 判定次要加载阶段是否应对离屏评论首屏请求施加轻量防抖：
 * - 用户在「简介」页连续点击推荐或连按返回浏览历史时，380ms 内的中间视频不触发评论接口与批量头像下载；
 * - 若存在通知/深链评论定位目标（`hasPendingCommentJump`）或评论区当前可见，立即拉取零延迟。
 */
export function shouldDeferOffscreenCommentLoad(
  isCommentTabVisible: boolean,
  hasPendingCommentJump: boolean
): boolean {
  return !isCommentTabVisible && !hasPendingCommentJump;
}

/** 按评论区可见性决定单次头像后台预取上限（离屏收敛至 8 张，切入评论区后补齐至 24 张）。 */
export function resolveCommentAvatarPrefetchLimit(isCommentTabVisible: boolean): number {
  return isCommentTabVisible ? VISIBLE_COMMENT_AVATAR_PREFETCH_LIMIT : OFFSCREEN_COMMENT_AVATAR_PREFETCH_LIMIT;
}

/**
 * 判定 `loadVideoSession` 拿到 DASH 流元数据后是否应执行 0:00 首段大包预热（2.5~4.25MB）：
 * - 返回上一视频或断点续播（`resumeMs > 0`）时，播放器将直接跳至目标时间戳分片，
 *   此时仅应预热 `init + sidx`（<=64KB），严禁拉取无用的 0:00 整段 GOP 挤占带宽并推高原生堆 `NativeBindingSize`。
 */
export function shouldAllowZeroOffsetPrewarm(resumeMs: number): boolean {
  return !Number.isFinite(resumeMs) || resumeMs <= 0;
}

export interface OrphanDashSessionCheckInput {
  publishedSid: number;
  disposed: boolean;
  gen: number;
  currentLoadGen: number;
  attempt: number;
  currentAttemptGen: number;
  playerStillMatches: boolean;
}

/**
 * 判定异步 `publishProxyDashSession` 返回后该本机代理会话是否已过期成为孤儿会话：
 * - 切视频、连按返回或页面销毁导致 `disposed / loadGen / attemptGen / player` 任意一项失配时，
 *   必须立刻取消 `publishedSid` 释放首段预热与滑动缓冲，严禁将其滞留于 `LocalMpdServer.sessions`
 *   导致空闲内存回收失效或阻塞新视频起播。
 */
export function shouldCancelOrphanDashSession(input: OrphanDashSessionCheckInput): boolean {
  if (input.publishedSid <= 0) {
    return false;
  }
  return input.disposed ||
    input.gen !== input.currentLoadGen ||
    input.attempt !== input.currentAttemptGen ||
    !input.playerStillMatches;
}
