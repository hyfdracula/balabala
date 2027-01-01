import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { isDolbyVisionQuality, isDolbyVisionTrack, isHdrQuality, isHdrTrack } from '../api/BiliApiJson';
import { NetUtil } from '../net/NetUtil';
import { AppSettings } from '../storage/PrefsStore';
import { isFpsCompatibleForSmoothSwitch } from './DashMpdBuilder';
import {
  DOLBY_VISION_MODE_COMPAT,
  isDolbyVisionTrackPlayable,
  isTrackBaseLayerCompatibleDolbyVision,
  needsDolbyVisionBaseLayerNormalize
} from './DolbyVisionPolicy';

export const AVPLAYER_MAX_INPLACE_RESETS: number = 4;
export const AVPLAYER_MAX_POOL_REUSE_RESETS: number = 2;
export const AVPLAYER_HDR_MODE_VIRGIN: number = -1;
export const AVPLAYER_HDR_MODE_SDR: number = 0;
export const AVPLAYER_HDR_MODE_HDR: number = 1;
export const LONG_PRESS_BOOST_RELEASE_GRACE_MS: number = 2500;
export const SEEK_IN_TRANSIT_SUPPRESS_MS: number = 2500;
export const SEEK_LANDED_PAST_TOLERANCE_MS: number = 1500;
export const SEEK_LANDED_FUTURE_TOLERANCE_MS: number = 1500;

export type PlayerSeekPrecisionMode = 'closest' | 'prev_sync';

export interface SeekTimeUpdateGateInput {
  seekPending: boolean;
  seekTargetMs: number;
  seekStartTs: number;
  timeMs: number;
  nowTs: number;
  currentSpeed: number;
  isPlaying: boolean;
}

/**
 * 决策点播用户拖动/滑动/空降与起播自愈的底层 AVPlayer SeekMode：
 * - 点播统一使用帧精确 `SEEK_CLOSEST`（'closest'），彻底消除 `SEEK_PREV_SYNC` 在长 GOP 视频及短视频上
 *   强制回退到上一关键帧导致实际落点总比目标早数秒（如拖到 2:04 落到 2:00）的问题；
 * - 直播流不执行点播精确跳转（由调用方前置拦截）。
 */
export function resolvePlayerSeekPrecisionMode(liveStreamMode: boolean): PlayerSeekPrecisionMode {
  return liveStreamMode ? 'prev_sync' : 'closest';
}

/**
 * 判断某播放时刻是否已落在帧精确 seek（SEEK_CLOSEST）目标的有效着陆窗口内：
 * - 播放态允许随在途耗时与当前倍速自然向前推进；
 * - 暂停态严格收窄至目标附近 +/-1.5s；
 * - 彻底淘汰旧版 SEEK_PREV_SYNC 时代被迫放宽的 15~20 秒粗容差。
 */
export function isSeekPositionWithinLandedWindow(
  posMs: number,
  targetMs: number,
  seekElapsedMs: number,
  currentSpeed: number,
  isPlaying: boolean
): boolean {
  if (!Number.isFinite(posMs) || !Number.isFinite(targetMs) || targetMs < 0) {
    return false;
  }
  const safeElapsed: number = Number.isFinite(seekElapsedMs) && seekElapsedMs > 0 ? seekElapsedMs : 0;
  const safeSpeed: number = Number.isFinite(currentSpeed) && currentSpeed > 0 ? Math.max(1.0, currentSpeed) : 1.0;
  const minLandedMs: number = Math.max(0, targetMs - SEEK_LANDED_PAST_TOLERANCE_MS);
  const maxLandedMs: number = isPlaying
    ? (targetMs + Math.round(safeElapsed * safeSpeed * 1.25) + SEEK_LANDED_FUTURE_TOLERANCE_MS)
    : (targetMs + SEEK_LANDED_FUTURE_TOLERANCE_MS);
  return posMs >= minLandedMs && posMs <= maxLandedMs;
}

/**
 * 决策在途 seek 期间（seekDone 抵达前）是否抑制原生 timeUpdate：
 * - 2.5s 正常在途窗口内一律抑制起跳前残留 timeUpdate（对齐鸿蒙官方 VideoPlayer / MusicPlayScene 规范），
 *   避免短视频微调（如 +1s）或 2:00 -> 2:04 在 600ms 后被旧位置拉回进度条并误清 seekPending；
 * - 超过 2.5s 仅在漏发 seekDone 且新位置确已落入目标着陆窗口时放行兜底，否则继续交由 seekWatchdog 4.5s 自愈。
 */
export function shouldSuppressTimeUpdateDuringSeek(input: SeekTimeUpdateGateInput): boolean {
  if (!input.seekPending || !Number.isFinite(input.seekTargetMs) || input.seekTargetMs < 0) {
    return false;
  }
  const seekElapsed: number = Math.max(0, input.nowTs - input.seekStartTs);
  if (seekElapsed < SEEK_IN_TRANSIT_SUPPRESS_MS) {
    return true;
  }
  return !isSeekPositionWithinLandedWindow(
    input.timeMs,
    input.seekTargetMs,
    seekElapsed,
    input.currentSpeed,
    input.isPlaying
  );
}

/**
 * 决策在途 seek 期间收到有效推进的 timeUpdate 后是否允许兜底清除 seekPending（仅作漏发 seekDone 兜底）。
 */
export function shouldClearSeekPendingOnTimeAdvance(input: SeekTimeUpdateGateInput): boolean {
  if (!input.seekPending || !Number.isFinite(input.seekTargetMs) || input.seekTargetMs < 0) {
    return false;
  }
  const seekElapsed: number = Math.max(0, input.nowTs - input.seekStartTs);
  if (seekElapsed < SEEK_IN_TRANSIT_SUPPRESS_MS) {
    return false;
  }
  return isSeekPositionWithinLandedWindow(
    input.timeMs,
    input.seekTargetMs,
    seekElapsed,
    input.currentSpeed,
    input.isPlaying
  );
}

/**
 * 判断底层 AVPlayer 是否应在下次切视频/重载时干净重建：
 * - 原生 HiStreamer/AVPlayer 经过连续多次 in-place reset() 易累积解码器/流媒体管线缓冲与状态残留；
 * - 达到阈值后直接从预热池 0ms 取出干净实例并异步释放旧实例，兼顾切视频速度与长时浏览不卡顿。
 */
export function shouldRebuildAvPlayerAfterResets(
  reuseResetCount: number,
  forceRebuild: boolean,
  hadFatalError: boolean,
  nativeState: string
): boolean {
  if (forceRebuild || hadFatalError || nativeState === 'error' || nativeState === 'released') {
    return true;
  }
  return reuseResetCount >= AVPLAYER_MAX_INPLACE_RESETS;
}

/**
 * 判断退页释放时是否允许将该 AVPlayer reset 后放回全局热池复用：
 * - 已连续 reset 多次或曾设置过非 1.0x 倍速的实例禁止回池，改为彻底 release 并异步预热新实例，
 *   防止原生内存及鸿蒙 AVPlayer.reset() 不复位倍速的残留污染后续点播或禁止调速的直播会话。
 */
export function shouldRecycleAvPlayerToPool(
  reuseResetCount: number,
  hadFatalError: boolean,
  poolOccupied: boolean,
  nativeSpeedDirty: boolean = false
): boolean {
  if (hadFatalError || poolOccupied || nativeSpeedDirty) {
    return false;
  }
  return reuseResetCount <= AVPLAYER_MAX_POOL_REUSE_RESETS;
}

/**
 * 判断底层 AVPlayer 在装填新流前是否需要因 SDR/HDR 渲染管线切换而强制干净重建：
 * - 鸿蒙原生 AVPlayer/HiStreamer 经 in-place reset() 复用的实例若此前承载过 SDR 或不同传输特性
 *   （BT.709 / HLG / PQ ST2084）的视频流，再次装填 HDR 流时可能残留旧解码器/Surface 动态范围状态，
 *   表现为仅色域切换但亮度未按 HDR 曲线提亮（手动切画质触发 forceRebuild=true 后才恢复正常）；
 * - 首次全新创建的空闲实例（AVPLAYER_HDR_MODE_VIRGIN）零重建开销，直接复用；
 * - SDR -> SDR 保持原位 reset() 秒切；任意涉及 HDR 的切换（SDR -> HDR、HDR -> SDR 或 HDR -> HDR 跨片源）
 *   强制干净重建并取用全新未污染实例，兼顾普通视频零损耗与 HDR 亮度/色域稳定生效。
 */
export function shouldRebuildAvPlayerForHdrTransition(
  lastHdrMode: number,
  targetIsHdr: boolean
): boolean {
  if (lastHdrMode === AVPLAYER_HDR_MODE_VIRGIN) {
    return false;
  }
  if (targetIsHdr) {
    return true;
  }
  return lastHdrMode === AVPLAYER_HDR_MODE_HDR;
}

/**
 * 判断全局预热池中的空闲 AVPlayer 是否允许被本次播放直接取用：
 * - 全新 `warmPool()` 创建的 virgin 实例（pooledLastHdrMode === -1）对 SDR 与 HDR 均可 0ms 直接复用；
 * - 经旧播放会话 `reset()` 回收的实例仅允许复用给普通 SDR 播放，禁止喂给 HDR 流，避免跨视频动态范围状态残留。
 */
export function canReusePooledAvPlayerForTarget(
  pooledLastHdrMode: number,
  targetIsHdr: boolean
): boolean {
  if (pooledLastHdrMode === AVPLAYER_HDR_MODE_VIRGIN) {
    return true;
  }
  if (targetIsHdr) {
    return false;
  }
  return pooledLastHdrMode === AVPLAYER_HDR_MODE_SDR;
}

/**
 * 判断切入直播流时是否必须强制重建原生 AVPlayer：
 * - 直播流在鸿蒙 AVPlayer 上严禁调用 setSpeed()，若当前复用的原生实例曾设置过非 1.0x 倍速，
 *   必须换用全新出厂 1.0x 实例，防止直播流继承上个点播视频的残留倍速。
 */
export function shouldRebuildAvPlayerForLiveStream(
  forceRebuild: boolean,
  nativeSpeedDirty: boolean
): boolean {
  return forceRebuild || nativeSpeedDirty;
}

/**
 * 决策点播流进入 prepared 态时是否必须显式调用原生 AVPlayer.setSpeed()：
 * - 鸿蒙 API 26 原生 AVPlayer 经 av.reset() 复用后不会自动将底层播放速率复位回 1.0x，会残留上一曲倍速；
 * - 因此除期望倍速 != 1.0x 外，只要该原生实例曾被设置过非 1.0x 倍速（nativeSpeedDirty=true），
 *   即使本次期望倍速为 1.0x 也必须显式下发 SPEED_FORWARD_1_00_X，严禁跳过并伪造去重缓存。
 */
export function shouldApplyNativeSpeedOnPrepare(
  liveStreamMode: boolean,
  desiredSpeed: number,
  nativeSpeedDirty: boolean
): boolean {
  if (liveStreamMode) {
    return false;
  }
  const cleanSpeed: number = Number.isFinite(desiredSpeed) && desiredSpeed > 0 ? desiredSpeed : 1.0;
  if (Math.abs(cleanSpeed - 1.0) > 0.01) {
    return true;
  }
  return nativeSpeedDirty;
}

/**
 * 决策播放/续播（play() 及 stateChange('playing')）时是否需要补发原生 AVPlayer.setSpeed()：
 * - 覆盖「完播态（completed）调整倍速后点击重播」以及「prepared -> playing 跃迁前 setSpeed 未落定/失同步」兜底；
 * - 在途已有未决 speedChangePending 时不重复发指令，避免打断原生变速。
 */
export function shouldSyncNativeSpeedOnResume(
  liveStreamMode: boolean,
  nativeState: string,
  desiredSpeed: number,
  nativeSpeedDirty: boolean,
  appliedNativeSpeedEnum: number,
  targetSpeedEnum: number,
  speedChangePending: boolean
): boolean {
  if (liveStreamMode || speedChangePending) {
    return false;
  }
  if (nativeState !== 'prepared' && nativeState !== 'playing' && nativeState !== 'paused') {
    return false;
  }
  if (appliedNativeSpeedEnum !== targetSpeedEnum) {
    const cleanSpeed: number = Number.isFinite(desiredSpeed) && desiredSpeed > 0 ? desiredSpeed : 1.0;
    return Math.abs(cleanSpeed - 1.0) > 0.01 || nativeSpeedDirty || appliedNativeSpeedEnum >= 0;
  }
  return false;
}

/**
 * 决策 `speedDoneGuardTimer` 超时（450ms）时是否允许补发一次 1.0x 原生 `setSpeed` 重试：
 * - 仅针对经 `av.reset()` 原位复用且此前存在非 1.0x 残留的跨片源恢复场景（`postResetDirtySpeedPending=true`）兜底一次，
 *   保障 #610 切集/换视频不串倍速；
 * - 正常播中长按倍速松手恢复 1.0x 期间（`postResetDirtySpeedPending=false`）严禁 450ms 二次补发 `setSpeed(1.0)`，
 *   避免硬解/SmartFluencyDecoding/AudioSink 被重复触发 `DoSetPlaybackSpeed + InjectCsdData` 造成二次卡顿。
 */
export function shouldRetryDirtySpeedResetOnTimeout(
  liveStreamMode: boolean,
  currentSpeed: number,
  postResetDirtySpeedPending: boolean,
  speedResetRetryCount: number
): boolean {
  if (liveStreamMode || !postResetDirtySpeedPending || speedResetRetryCount >= 1) {
    return false;
  }
  const cleanSpeed: number = Number.isFinite(currentSpeed) && currentSpeed > 0 ? currentSpeed : 1.0;
  return Math.abs(cleanSpeed - 1.0) <= 0.01;
}

/**
 * 决策当前 `BUFFERING_START` 是否允许计入「卡顿自动降画质」窗口：
 * - 长按临时倍速期间及松手恢复 1.0x 后的短稳定窗（`LONG_PRESS_BOOST_RELEASE_GRACE_MS`）内均豁免，
 *   避免松手瞬态码率/并发回落抖动误触发重建播放器降画质引发 1~3 秒卡顿。
 */
export function shouldAllowStutterDowngradeNow(
  longPressBoostActive: boolean,
  nowTs: number,
  releaseGraceUntilTs: number
): boolean {
  if (longPressBoostActive) {
    return false;
  }
  if (Number.isFinite(releaseGraceUntilTs) && releaseGraceUntilTs > 0 &&
    Number.isFinite(nowTs) && nowTs < releaseGraceUntilTs) {
    return false;
  }
  return true;
}

/**
 * 决策 `streamBtrParallelTail` 在松手降速主动让渡回单连接模式（`yielded=true`）后是否继续串行拉流：
 * - 若在首个分片提交前（`nextStart === curStart`）即检测到松手降速并主动让渡，必须无损交还单连接分支续传，
 *   严禁因严格大于判断 `nextStart > curStart` 误判失败而中断本机代理 TCP 连接触发重连卡顿。
 */
export function shouldResumeSerialAfterBtrYield(
  yielded: boolean,
  nextStart: number,
  curStart: number,
  tailEnd: number
): boolean {
  if (!Number.isFinite(nextStart) || !Number.isFinite(curStart) || !Number.isFinite(tailEnd)) {
    return false;
  }
  if (nextStart < 0 || nextStart > tailEnd) {
    return false;
  }
  if (yielded) {
    return nextStart >= curStart;
  }
  return nextStart > curStart;
}

export interface VideoRenderBox {
  w: number;
  h: number;
}

/**
 * 解算当前舞台与视频朝向下实际生效的画面比例模式（#687）：
 * - 除 `'stretch'`（拉伸铺满）外，`'fit'` / `'fill'` / `'16:9'` / `'4:3'` / `'1:1'` 均原样透传；
 * - `'stretch'` 仅在全屏舞台（含 Story 全屏沉浸舞台）且舞台与视频同朝向时生效：
 *   - 横屏/方形视频（`!(videoH > videoW * 1.05)`）：仅在横屏全屏舞台（`isFullscreen && stageW > stageH`）下拉伸铺满
 *     （如横屏下 16:9 拉伸适配 16:9.5 阔折叠 / 16:10 平板 / 20:9 直板屏）；
 *     处于竖屏非全屏、竖屏全屏、竖屏 Story、方屏（`stageW <= stageH`）或非全屏左右分栏时自动回退 `'fit'` 保持原比例；
 *   - 竖屏视频（`videoH > videoW * 1.05`）：仅在竖屏全屏舞台（`isFullscreen && stageH > stageW`）下拉伸铺满；
 *     处于非全屏 16:9 顶部小窗、横屏全屏或横屏 Story 舞台时自动回退 `'fit'` 防止横向拉宽变形。
 */
export function resolveEffectiveVideoAspectMode(
  aspectMode: string,
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  isFullscreen: boolean
): string {
  if (aspectMode !== 'stretch') {
    return aspectMode;
  }
  if (!isFullscreen) {
    return 'fit';
  }
  const sw: number = Number.isFinite(stageW) && stageW > 1 ? stageW : 390;
  const sh: number = Number.isFinite(stageH) && stageH > 1 ? stageH : 220;
  const hasDim: boolean = Number.isFinite(videoW) && videoW > 0 && Number.isFinite(videoH) && videoH > 0;
  const isPortraitVideo: boolean = hasDim && videoH > videoW * 1.05;
  if (isPortraitVideo) {
    return sh > sw ? 'stretch' : 'fit';
  }
  return sw > sh ? 'stretch' : 'fit';
}

/**
 * 全平台零拉伸视频渲染尺寸计算器（对齐 PiliPlus 6 档画面比例）：
 * - 'fit'（默认适应）：严格保持视频原始宽高比完整落在舞台内，绝不拉伸变形；
 * - 'fill'（裁剪填充）：严格保持视频原始宽高比铺满舞台并对称裁剪边缘，绝不拉伸变形；
 * - 'stretch'（拉伸铺满）：仅用户显式指定时占满舞台；
 * - '16:9' / '4:3' / '1:1'：按指定目标画幅无变形居中等比适配。
 */
export function computeVideoRenderBox(
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  aspectMode: string
): VideoRenderBox {
  const sw: number = stageW > 1 ? stageW : 390;
  const sh: number = stageH > 1 ? stageH : 220;
  if (aspectMode === 'stretch') {
    return { w: sw, h: sh };
  }
  let targetRatio: number = (videoW > 0 && videoH > 0) ? (videoW / videoH) : (16 / 9);
  if (aspectMode === '16:9') {
    targetRatio = 16 / 9;
  } else if (aspectMode === '4:3') {
    targetRatio = 4 / 3;
  } else if (aspectMode === '1:1') {
    targetRatio = 1.0;
  }
  const stageRatio: number = sw / sh;
  if (aspectMode === 'fill') {
    if (targetRatio > stageRatio) {
      return { w: Math.ceil(sh * targetRatio), h: sh };
    }
    return { w: sw, h: Math.ceil(sw / targetRatio) };
  }
  if (targetRatio > stageRatio) {
    return { w: sw, h: Math.max(1, Math.round(sw / targetRatio)) };
  }
  return { w: Math.max(1, Math.round(sh * targetRatio)), h: sh };
}

export interface PrematureCompletedInput {
  liveStreamMode: boolean;
  totalDurMs: number;
  hadUpstreamErr: boolean;
  nativeCurMs: number;
  lastKnownPosMs: number;
  seekPending: boolean;
  seekTargetMs: number;
  firstFrameEmitted: boolean;
  lastPosWallTs: number;
  currentSpeed: number;
  resumeAnchorPosMs: number;
  resumeStartedTs: number;
  resumeGuardUntilTs: number;
  nowTs: number;
}

/**
 * 判定本次 AVPlayer `completed` 是否属于网络短暂卡顿/断流引发的假完播（Premature EOF）：
 * - 仅对点播生效，直播流沿用专用断流重连逻辑；
 * - 同时校验原生 currentTime 与按实测时间推进投影出的可达最大位置，覆盖 Histreamer 断流停在中途与断流瞬间把 currentTime 贴齐 duration 两种表现；
 * - 兼容正常播完、高倍速、后台长时听视频、空降跳过片尾与手动拖至结尾，绝不误拦真实完播。
 * 返回值：>= 0 表示应原位恢复续播的毫秒位置，-1 表示真实完播。
 */
export function evaluatePrematureCompletedState(input: PrematureCompletedInput): number {
  if (input.liveStreamMode) {
    return -1;
  }
  const totalDurMs: number = input.totalDurMs;
  if (totalDurMs <= 0) {
    return -1;
  }
  if (totalDurMs < 6000) {
    if (!input.hadUpstreamErr) {
      return -1;
    }
    const posShort: number = Math.max(0, input.lastKnownPosMs);
    return posShort < Math.floor(totalDurMs * 0.5) ? posShort : -1;
  }
  const endToleranceMs: number = totalDurMs < 8000
    ? Math.max(2000, Math.floor(totalDurMs * 0.35))
    : Math.min(8000, Math.max(4000, Math.floor(totalDurMs * 0.02)));
  const endThresholdMs: number = Math.max(0, totalDurMs - endToleranceMs);

  const nativeCur: number = input.nativeCurMs;
  const knownPos: number = (input.seekPending && input.seekTargetMs >= 0)
    ? Math.max(input.lastKnownPosMs, input.seekTargetMs)
    : input.lastKnownPosMs;

  // 情况 0：锁屏/播控中心暂停后刚点恢复播放（resumeGuard 保护窗内），严禁因暂停期间连接断开触发的假 EOF 误切下一集
  const nowTs: number = input.nowTs;
  if (input.resumeAnchorPosMs >= 0 && input.resumeAnchorPosMs < endThresholdMs && nowTs <= input.resumeGuardUntilTs) {
    const elapsedSinceResume: number = input.resumeStartedTs > 0 ? Math.max(0, nowTs - input.resumeStartedTs) : 0;
    const speedBoundResume: number = Math.max(1.0, input.currentSpeed) * 1.25;
    const maxPosFromResume: number = input.resumeAnchorPosMs + elapsedSinceResume * speedBoundResume + 3500;
    if (maxPosFromResume < endThresholdMs) {
      return Math.max(0, input.resumeAnchorPosMs);
    }
  }

  // completed 时原生时钟可能归零。续播保护优先，真实片尾交由上层决定暂停、循环或切集。
  if (nativeCur === 0 && !input.seekPending && input.firstFrameEmitted && knownPos >= endThresholdMs) {
    return -1;
  }

  // 情况 1：AVPlayer 自身汇报的当前进度明显早于片尾阈值
  if (nativeCur >= 0 && nativeCur < endThresholdMs) {
    const bestPos: number = (knownPos >= 0 && knownPos < endThresholdMs)
      ? Math.max(nativeCur, knownPos)
      : nativeCur;
    return Math.max(0, bestPos);
  }

  // 情况 2：部分网络断流或起播首包截断时底层会在进入 completed 瞬间将 currentTime 贴齐总时长，
  // 校验距上次有效进度/起播锚点的真实流逝时间是否可能抵达片尾（同时覆盖从未看过的视频在首帧前 knownPos===0 即异常跳尾的场景）
  if (knownPos >= 0 && knownPos < endThresholdMs && input.lastPosWallTs > 0) {
    const elapsedWallMs: number = Math.max(0, nowTs - input.lastPosWallTs);
    const speedBound: number = Math.max(1.0, input.currentSpeed) * 1.25;
    const projectedMaxPosMs: number = knownPos + elapsedWallMs * speedBound + 3500;
    if (projectedMaxPosMs < endThresholdMs) {
      return Math.max(0, knownPos);
    }
  }
  return -1;
}

export interface SuddenEofTimeJumpInput {
  liveStreamMode: boolean;
  seekPending: boolean;
  timeMs: number;
  totalDurMs: number;
  lastKnownPosMs: number;
  lastPosWallTs: number;
  currentSpeed: number;
  resumeAnchorPosMs: number;
  resumeStartedTs: number;
  resumeGuardUntilTs: number;
  nowTs: number;
}

/**
 * 拦截无 seek 情况下 timeUpdate 突然贴齐片尾的异常跳变（含从未看过的视频起播首帧前即跳至片尾）：
 * - 须在 markFirstFrameRendered 与更新 lastKnownPosMs 之前执行，避免污染首帧状态并击穿 evaluatePrematureCompletedState。
 */
export function shouldIgnoreSuddenEofTimeJump(input: SuddenEofTimeJumpInput): boolean {
  if (input.liveStreamMode || input.seekPending) {
    return false;
  }
  if (!Number.isFinite(input.timeMs) || input.timeMs <= 0 || !Number.isFinite(input.totalDurMs) || input.totalDurMs < 6000) {
    return false;
  }
  const endTolJump: number = input.totalDurMs < 8000
    ? Math.max(2000, Math.floor(input.totalDurMs * 0.35))
    : Math.min(8000, Math.max(4000, Math.floor(input.totalDurMs * 0.02)));
  const endThrJump: number = Math.max(0, input.totalDurMs - endTolJump);
  const inResumeGuard: boolean = input.resumeAnchorPosMs >= 0 && input.nowTs <= input.resumeGuardUntilTs;
  const refPos: number = inResumeGuard
    ? Math.min(input.lastKnownPosMs >= 0 ? input.lastKnownPosMs : input.resumeAnchorPosMs, input.resumeAnchorPosMs)
    : input.lastKnownPosMs;
  if (refPos < 0 || refPos >= endThrJump || input.timeMs < endThrJump) {
    return false;
  }
  const refTs: number = (input.resumeStartedTs > 0 && input.nowTs <= input.resumeGuardUntilTs)
    ? input.resumeStartedTs
    : input.lastPosWallTs;
  const elapsedTickMs: number = refTs > 0 ? Math.max(0, input.nowTs - refTs) : 0;
  const maxReachableMs: number = refPos + elapsedTickMs * Math.max(1.0, input.currentSpeed) * 1.35 + 6000;
  return input.timeMs > maxReachableMs;
}

/**
 * 判定起播阶段待执行的初始定位点（pendingSeekMs / startMs）是否贴死或越过片尾：
 * - 若新视频起播即携带 >= duration - endGuardMs 的定位点，原生 AVPlayer 会在首帧瞬间滑入 completed 态；
 * - 常规视频（>= 4s）保留 1.5s 片尾安全裕度，极短视频保留 20%（至少 400ms）裕度。
 */
export function shouldDropStartupSeekNearEnd(targetSeekMs: number, totalDurationMs: number): boolean {
  if (!Number.isFinite(targetSeekMs) || targetSeekMs <= 0) {
    return false;
  }
  if (!Number.isFinite(totalDurationMs) || totalDurationMs <= 0) {
    return false;
  }
  const endGuardMs: number = totalDurationMs >= 4000
    ? 1500
    : Math.max(400, Math.floor(totalDurationMs * 0.2));
  return targetSeekMs >= (totalDurationMs - endGuardMs);
}

/** 在起播装填流前校验初始 startMs：贴近/越过片尾时归零从头起播，避免直接进入已播完态 */
export function sanitizeStartupStartPosMs(startMs: number, durationMs: number): number {
  const safeMs: number = Number.isFinite(startMs) && startMs > 0 ? Math.floor(startMs) : 0;
  if (safeMs <= 0) {
    return 0;
  }
  if (shouldDropStartupSeekNearEnd(safeMs, durationMs)) {
    return 0;
  }
  return safeMs;
}

/**
 * 传输层纯逻辑选轨、CDN 优选、多码率阶梯与杜比视界/HDR 降级引擎（零 HarmonyOS SDK 依赖）：
 * 全链路严格坚守 `126 (杜比视界) -> 125 (HDR 真彩) -> 120 (4K SDR)` 降级顺序与 Stage 1 125 保留不误降 AVC。
 */
export class PlaybackTransport {
  static cloneTrackWithCdn(t: VideoStreamTrack, cfg: AppSettings, isAudio: boolean): VideoStreamTrack {
    const enforceDirectCell: boolean = cfg.biliDirectTraffic && NetUtil.isCellular();
    const ordered: string[] = (isAudio && cfg.audioIgnoreCdn && !enforceDirectCell)
      ? [t.baseUrl].concat(t.backupUrls)
      : NetUtil.buildOrderedCdnUrls(t.baseUrl, t.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost);
    const primaryUrl: string = ordered.length > 0 ? ordered[0] : t.baseUrl;
    const backups: string[] = ordered.length > 1 ? ordered.slice(1) : t.backupUrls;
    return {
      id: t.id,
      label: t.label,
      baseUrl: primaryUrl,
      backupUrls: backups,
      bandwidth: t.bandwidth,
      mimeType: t.mimeType,
      codecs: t.codecs,
      width: t.width,
      height: t.height,
      frameRate: t.frameRate,
      initRange: t.initRange,
      indexRange: t.indexRange
    };
  }

  static codecFamilyOf(codecs: string): string {
    const low: string = codecs.toLowerCase().trim();
    if (low.startsWith('dvh1') || low.startsWith('dvhe') || low.startsWith('dav1')) {
      return 'dv';
    }
    if (low.startsWith('hev1.2.') || low.startsWith('hvc1.2.')) {
      return 'hevc10';
    }
    if (low.startsWith('hev') || low.startsWith('hvc')) {
      return 'hevc';
    }
    if (low.startsWith('av01.')) {
      const parts: string[] = low.split('.');
      if (parts.length >= 4 && (parts[3] === '10' || parts[3] === '12')) {
        return 'av1_10';
      }
      return 'av1';
    }
    if (low.startsWith('av1')) {
      return 'av1';
    }
    return 'avc';
  }

  static matchesPreferredCodec(codecs: string, prefer: string): boolean {
    const low: string = codecs.toLowerCase().trim();
    if (prefer === 'hevc') {
      return low.startsWith('hev') || low.startsWith('hvc') || low.startsWith('dvh1') || low.startsWith('dvhe');
    }
    if (prefer === 'av1') {
      return low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');
    }
    return low.startsWith('avc');
  }

  static audioQualityRank(id: number): number {
    if (id === 30251) {
      return 5; // Hi-Res 无损
    }
    if (id === 30250) {
      return 4; // 杜比全景声
    }
    if (id === 30280) {
      return 3; // 192K 高品质
    }
    if (id === 30232) {
      return 2; // 132K 均衡
    }
    if (id === 30216) {
      return 1; // 64K 省流
    }
    return 0;
  }

  static pickBestAudioTrack(tracks: VideoStreamTrack[], targetAudioQn: number): VideoStreamTrack {
    for (let i = 0; i < tracks.length; i++) {
      if (tracks[i].id === targetAudioQn) {
        return tracks[i];
      }
    }
    const targetRank: number = PlaybackTransport.audioQualityRank(targetAudioQn);
    let bestBelow: VideoStreamTrack | null = null;
    let bestBelowRank: number = -1;
    let lowestTrack: VideoStreamTrack = tracks[0];
    let lowestRank: number = PlaybackTransport.audioQualityRank(tracks[0].id);
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      const rk: number = PlaybackTransport.audioQualityRank(t.id);
      if (rk <= targetRank && (bestBelow === null || rk > bestBelowRank || (rk === bestBelowRank && t.bandwidth > bestBelow.bandwidth))) {
        bestBelow = t;
        bestBelowRank = rk;
      }
      if (rk < lowestRank) {
        lowestRank = rk;
        lowestTrack = t;
      }
    }
    return bestBelow !== null ? bestBelow : lowestTrack;
  }

  static isUhdTrack(t: VideoStreamTrack): boolean {
    return t.id >= 120 || t.width >= 2560 || t.height >= 1440;
  }

  static codecPriorityScore(
    codecs: string,
    prefer: string,
    hdrCandidate: boolean,
    uhdCandidate: boolean = false
  ): number {
    const low: string = codecs.toLowerCase().trim();
    const isAvcLike: boolean = low.startsWith('avc');
    const isHevcLike: boolean = low.startsWith('hev') || low.startsWith('hvc') ||
      low.startsWith('dvh1') || low.startsWith('dvhe');
    const isAv1Like: boolean = low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');

    // 智能默认编码策略（对齐官方客户端）：4K/8K/HDR 优先 HEVC（码率减半、硬解缓冲翻倍、消除高码率卡顿），1080P 及以下优先 AVC 极速起播
    if (prefer === 'auto' || prefer === '') {
      if (hdrCandidate || uhdCandidate) {
        if (isHevcLike) {
          return 100;
        }
        if (isAvcLike) {
          return 75;
        }
        if (isAv1Like) {
          return 55;
        }
        return 30;
      }
      if (isAvcLike) {
        return 100;
      }
      if (isHevcLike) {
        return 85;
      }
      if (isAv1Like) {
        return 55;
      }
      return 30;
    }

    if (PlaybackTransport.matchesPreferredCodec(codecs, prefer)) {
      return 100;
    }
    if (hdrCandidate) {
      // 鸿蒙硬件解码对 10-bit HEVC HDR10/HLG/Vivid 兼容性最高，次选 AV1
      if (isHevcLike) {
        return 85;
      }
      if (isAv1Like) {
        return 60;
      }
      return 40;
    }
    if (uhdCandidate) {
      if (isHevcLike) {
        return 85;
      }
      if (isAvcLike) {
        return 75;
      }
      if (isAv1Like) {
        return 55;
      }
      return 30;
    }
    if (isAvcLike) {
      return 80;
    }
    if (isHevcLike) {
      return 70;
    }
    if (isAv1Like) {
      return 50;
    }
    return 30;
  }

  /**
   * 构造同编码清晰度阶梯（按 id / bandwidth 升序）：
   * - 包含 <= effectiveTarget 且与目标轨同编码族的所有档位，用于低清极速出首帧 + 无缝升清 + 原位切画质；
   * - HDR / 杜比视界 / 10-bit 轨道必须独占单轨 MPD，禁止与 8-bit SDR 轨混入同一 AdaptationSet。
   */
  static buildVideoLadder(
    rawTracks: VideoStreamTrack[],
    targetTrack: VideoStreamTrack,
    cfg: AppSettings
  ): VideoStreamTrack[] {
    if (isHdrTrack(targetTrack)) {
      return [PlaybackTransport.cloneTrackWithCdn(targetTrack, cfg, false)];
    }
    const targetFamily: string = PlaybackTransport.codecFamilyOf(targetTrack.codecs);
    const byQn: Map<number, VideoStreamTrack> = new Map<number, VideoStreamTrack>();
    for (let i = 0; i < rawTracks.length; i++) {
      const t: VideoStreamTrack = rawTracks[i];
      if (t.id > targetTrack.id || isHdrTrack(t)) {
        continue;
      }
      if (PlaybackTransport.codecFamilyOf(t.codecs) !== targetFamily) {
        continue;
      }
      if (!isFpsCompatibleForSmoothSwitch(t, targetTrack)) {
        continue;
      }
      const existing: VideoStreamTrack | undefined = byQn.get(t.id);
      if (existing === undefined || t.bandwidth < existing.bandwidth) {
        byQn.set(t.id, PlaybackTransport.cloneTrackWithCdn(t, cfg, false));
      }
    }
    byQn.set(targetTrack.id, PlaybackTransport.cloneTrackWithCdn(targetTrack, cfg, false));
    const list: VideoStreamTrack[] = [];
    byQn.forEach((v: VideoStreamTrack) => {
      list.push(v);
    });
    list.sort((a: VideoStreamTrack, b: VideoStreamTrack) => {
      if (a.id !== b.id) {
        return a.id - b.id;
      }
      return a.bandwidth - b.bandwidth;
    });
    return list;
  }

  /** 选择低清秒开起播轨：优先 480P (32)，其次 360P (16)，再次低于目标轨的最低档位 */
  static pickQuickStartTrack(
    ladder: VideoStreamTrack[],
    targetTrack: VideoStreamTrack,
    isCellular: boolean
  ): VideoStreamTrack | null {
    if (ladder.length <= 1) {
      return null;
    }
    let pick480: VideoStreamTrack | null = null;
    let pick360: VideoStreamTrack | null = null;
    let lowestBelow: VideoStreamTrack | null = null;
    for (let i = 0; i < ladder.length; i++) {
      const t: VideoStreamTrack = ladder[i];
      if (t.id >= targetTrack.id) {
        continue;
      }
      if (lowestBelow === null) {
        lowestBelow = t;
      }
      if (t.id === 32) {
        pick480 = t;
      } else if (t.id === 16) {
        pick360 = t;
      }
    }
    if (isCellular) {
      if (pick360 !== null) {
        return pick360;
      }
      if (pick480 !== null) {
        return pick480;
      }
    } else {
      if (pick480 !== null) {
        return pick480;
      }
      if (pick360 !== null) {
        return pick360;
      }
    }
    return lowestBelow;
  }

  static pickHdrFallbackTrack(
    tracks: VideoStreamTrack[],
    failedTrack: VideoStreamTrack,
    preferCodec: string,
    cfg: AppSettings,
    hdrSupported: boolean
  ): VideoStreamTrack | null {
    // 1. 杜比视界 (126) 失败且屏幕支持 HDR 并开启 HDR 开关时，优先降级到 HDR 真彩 (125) HEVC 10-bit，再降级至 4K SDR (120)
    if (failedTrack.id === 126 && hdrSupported && cfg.hdrPlayEnabled) {
      let best125: VideoStreamTrack | null = null;
      let best125Score: number = -1;
      for (let i = 0; i < tracks.length; i++) {
        const t: VideoStreamTrack = tracks[i];
        if (t.id === 125 && !isDolbyVisionTrack(t)) {
          const sc: number = PlaybackTransport.codecPriorityScore(t.codecs, 'hevc', true, true);
          if (sc > best125Score) {
            best125Score = sc;
            best125 = t;
          }
        }
      }
      if (best125 !== null) {
        return PlaybackTransport.cloneTrackWithCdn(best125, cfg, false);
      }
    }
    // 2. 若 125 的 AV1 10-bit 失败，先尝试同档位 125 HEVC 10-bit
    if (failedTrack.id === 125 && PlaybackTransport.codecFamilyOf(failedTrack.codecs) !== 'hevc10' &&
      PlaybackTransport.codecFamilyOf(failedTrack.codecs) !== 'hevc') {
      for (let i = 0; i < tracks.length; i++) {
        const t: VideoStreamTrack = tracks[i];
        const fam: string = PlaybackTransport.codecFamilyOf(t.codecs);
        if (t.id === 125 && !isDolbyVisionTrack(t) && (fam === 'hevc10' || fam === 'hevc')) {
          return PlaybackTransport.cloneTrackWithCdn(t, cfg, false);
        }
      }
    }
    // 3. 最终降级到同源最高画质 SDR DASH 轨（如 4K 120 / 1080P60 / 1080P）
    let bestSdr: VideoStreamTrack | null = null;
    let bestSdrScore: number = -1;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      // 回退不能反向升到 8K，避免再次超出解码能力和产生额外流量。
      if (t.id > 120 || isHdrTrack(t) || isDolbyVisionTrack(t)) {
        continue;
      }
      const sc: number = PlaybackTransport.codecPriorityScore(t.codecs, preferCodec, false, PlaybackTransport.isUhdTrack(t));
      if (bestSdr === null || t.id > bestSdr.id || (t.id === bestSdr.id && sc > bestSdrScore)) {
        bestSdr = t;
        bestSdrScore = sc;
      }
    }
    return bestSdr !== null ? PlaybackTransport.cloneTrackWithCdn(bestSdr, cfg, false) : null;
  }

  static pickBestVideoTrack(
    tracks: VideoStreamTrack[],
    targetQn: number,
    preferCodec: string = 'auto',
    allowAutoHdr: boolean = false,
    hdrEnabled: boolean = true,
    _exactQuality: boolean = false,
    dvSupported: boolean = false,
    hdrSupported: boolean = false,
    dvMode: string = DOLBY_VISION_MODE_COMPAT
  ): VideoStreamTrack {
    let pool: VideoStreamTrack[] = tracks;
    let dvDowngraded: boolean = false;
    // 按设备能力与用户杜比策略过滤不可直播的杜比视界轨（如 compat 模式下的 Profile 5 dvh1.05.* 或 downgrade 下的全部 126），
    // 同时放行具备标准 HLG/HDR10/SDR 兼容基础层的 Profile 8 杜比轨（hvc1.2.* / dvh1.08.*）与 unlock_all 模式
    const playablePool: VideoStreamTrack[] = [];
    let filteredAnyDv: boolean = false;
    for (let i = 0; i < tracks.length; i++) {
      if (isDolbyVisionTrackPlayable(tracks[i], dvSupported, dvMode)) {
        playablePool.push(tracks[i]);
      } else {
        filteredAnyDv = true;
      }
    }
    if (filteredAnyDv && playablePool.length > 0) {
      pool = playablePool;
      if (isDolbyVisionQuality(targetQn)) {
        let stillHas126: boolean = false;
        for (let i = 0; i < playablePool.length; i++) {
          if (playablePool[i].id === 126) {
            stillHas126 = true;
            break;
          }
        }
        if (!stillHas126) {
          dvDowngraded = true;
        }
      }
    }

    let effectiveQn: number = targetQn;
    if (dvDowngraded) {
      // 杜比视界自动降级策略：屏幕支持 HDR 且开启 HDR 开关时优先降级至 HDR 真彩 (125)，片源无 125 轨或不支持 HDR 时再降级至 4K SDR (120)
      effectiveQn = (hdrEnabled && hdrSupported) ? 125 : 120;
    } else if (allowAutoHdr && hdrEnabled && effectiveQn >= 120 && effectiveQn <= 125) {
      // Wi-Fi 4K 默认画质在 HDR 屏幕 + 开启 HDR 播放时：优先 HDR 真彩 (125)；
      // 若片源无 125 轨但具备可安全直出的兼容层杜比视界 (126，如 Profile 8.4 HLG / 8.1 HDR10)，自动优先选用 126 避免退回 4K SDR
      let has125: boolean = false;
      let hasCompat126: boolean = false;
      for (let i = 0; i < pool.length; i++) {
        if (pool[i].id === 125) {
          has125 = true;
          break;
        }
        if (pool[i].id === 126 && isTrackBaseLayerCompatibleDolbyVision(pool[i]) &&
          isDolbyVisionTrackPlayable(pool[i], dvSupported, dvMode)) {
          hasCompat126 = true;
        }
      }
      if (has125) {
        effectiveQn = 125;
      } else if (hasCompat126) {
        effectiveQn = 126;
      }
    }

    // 仅在关闭 HDR 开关，或由杜比视界降级到不支持 HDR 的屏幕时，跳过 10-bit HDR 轨直取清晰 SDR 轨（4K 120 等）
    const avoidHdr: boolean = (dvDowngraded && (!hdrEnabled || !hdrSupported)) ||
      (!hdrEnabled && !isHdrQuality(effectiveQn));

    // 1. 优先寻找匹配目标清晰度且编码兼容度最高的轨道
    let exactBest: VideoStreamTrack | null = null;
    let exactScore: number = -1;
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id === effectiveQn && !(avoidHdr && isHdrTrack(t))) {
        const sc: number = PlaybackTransport.codecPriorityScore(t.codecs, preferCodec, isHdrTrack(t), PlaybackTransport.isUhdTrack(t));
        if (sc > exactScore) {
          exactScore = sc;
          exactBest = t;
        }
      }
    }
    if (exactBest === null && avoidHdr && effectiveQn >= 120) {
      // 兜底：若 4K (120) 档位仅存在 10-bit 编码轨（非 125 HDR 真彩、非杜比视界），仍优先保留 4K 而非跌回 1080P
      for (let i = 0; i < pool.length; i++) {
        const t: VideoStreamTrack = pool[i];
        if (t.id === 120 && !isDolbyVisionTrack(t)) {
          const sc: number = PlaybackTransport.codecPriorityScore(t.codecs, preferCodec, false, true);
          if (sc > exactScore) {
            exactScore = sc;
            exactBest = t;
          }
        }
      }
    }
    if (exactBest !== null) {
      return exactBest;
    }
    // 2. 否则找不超过 effectiveQn 的最高清轨道
    let best: VideoStreamTrack | null = null;
    let bestScore: number = -1;
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id > effectiveQn) {
        continue;
      }
      if (avoidHdr && isHdrTrack(t)) {
        continue;
      }
      const sc: number = PlaybackTransport.codecPriorityScore(t.codecs, preferCodec, isHdrTrack(t), PlaybackTransport.isUhdTrack(t));
      if (best === null || t.id > best.id || (t.id === best.id && sc > bestScore)) {
        best = t;
        bestScore = sc;
      }
    }
    if (best !== null) {
      return best;
    }
    // 3. 若全部轨道高于 effectiveQn（或仅剩 HDR 轨），回退选取最低可用档位（优先 SDR）
    let fallback: VideoStreamTrack = pool[0];
    for (let i = 1; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      const tHdr: boolean = isHdrTrack(t);
      const fbHdr: boolean = isHdrTrack(fallback);
      if (avoidHdr && tHdr !== fbHdr) {
        if (!tHdr) {
          fallback = t;
        }
        continue;
      }
      if (t.id < fallback.id || (t.id === fallback.id &&
        PlaybackTransport.codecPriorityScore(t.codecs, preferCodec, tHdr, PlaybackTransport.isUhdTrack(t)) >
        PlaybackTransport.codecPriorityScore(fallback.codecs, preferCodec, fbHdr, PlaybackTransport.isUhdTrack(fallback)))) {
        fallback = t;
      }
    }
    return fallback;
  }

  static pickStage1SafeTrack(
    bundle: PlayStreamBundle,
    currentLadder: VideoStreamTrack[],
    quickTrack: VideoStreamTrack | null,
    cfg: AppSettings,
    exactQualityActive: boolean,
    fallbackTargetQuality: number,
    dvSupported: boolean,
    hdrSupported: boolean
  ): VideoStreamTrack {
    const baseCandidate: VideoStreamTrack = quickTrack !== null
      ? quickTrack
      : currentLadder[currentLadder.length - 1];
    const dvMode: string = cfg.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
    // 若当前为可直播的杜比视界 (126) 轨在代理链路偶发异常：
    // - 需本机代理做 dvh1->hvc1 init 归一化的轨道切直连会绕开归一化，直接沿 126 -> 125 -> 120 降级；
    // - 其余标准 hvc1/hev1 兼容杜比轨先保留 126 走直连重试，若直连仍解码失败再由 Stage 2 顺延 126 -> 125 -> 120
    if (baseCandidate.id === 126 && isDolbyVisionTrackPlayable(baseCandidate, dvSupported, dvMode)) {
      if (!dvSupported && needsDolbyVisionBaseLayerNormalize(baseCandidate.codecs)) {
        const dvFb: VideoStreamTrack | null = PlaybackTransport.pickHdrFallbackTrack(
          bundle.dashVideos, baseCandidate, cfg.preferVideoCodec, cfg, hdrSupported
        );
        if (dvFb !== null) {
          return dvFb;
        }
      } else {
        return baseCandidate;
      }
    }
    // 若当前为 HDR 真彩 (125) 在代理链路偶发异常，Stage 1 切换直连时先保留 125（优先 HEVC 10-bit），避免未验证解码即骤降 1080P AVC；
    // 若直连 125 仍解码失败，再由 Stage 2 (pickHdrFallbackTrack) 依次平滑降级至 4K SDR (120)
    if (baseCandidate.id === 125 && !isDolbyVisionTrack(baseCandidate)) {
      const fam: string = PlaybackTransport.codecFamilyOf(baseCandidate.codecs);
      if (fam !== 'hevc10' && fam !== 'hevc') {
        for (let i = 0; i < bundle.dashVideos.length; i++) {
          const t: VideoStreamTrack = bundle.dashVideos[i];
          const tf: string = PlaybackTransport.codecFamilyOf(t.codecs);
          if (t.id === 125 && !isDolbyVisionTrack(t) && (tf === 'hevc10' || tf === 'hevc')) {
            return PlaybackTransport.cloneTrackWithCdn(t, cfg, false);
          }
        }
      }
      return baseCandidate;
    }
    // 若主链路使用了 HEVC / AV1 或超 1080P 轨失败，二级兜底自动选用全机型硬解最稳的 AVC 轨道（手动指定高画质时优先保持同画质 AVC）
    const capQn: number = exactQualityActive ? fallbackTargetQuality : Math.min(fallbackTargetQuality, 80);
    if (PlaybackTransport.codecFamilyOf(baseCandidate.codecs) !== 'avc' || (!exactQualityActive && baseCandidate.id > 80)) {
      const avcTracks: VideoStreamTrack[] = [];
      for (let i = 0; i < bundle.dashVideos.length; i++) {
        if (PlaybackTransport.codecFamilyOf(bundle.dashVideos[i].codecs) === 'avc' && !isHdrTrack(bundle.dashVideos[i])) {
          avcTracks.push(bundle.dashVideos[i]);
        }
      }
      if (avcTracks.length > 0) {
        const safeAvc: VideoStreamTrack = PlaybackTransport.pickBestVideoTrack(
          avcTracks, capQn, 'avc', false, true, false, dvSupported, hdrSupported, dvMode
        );
        return PlaybackTransport.cloneTrackWithCdn(safeAvc, cfg, false);
      }
    }
    return baseCandidate;
  }
}
