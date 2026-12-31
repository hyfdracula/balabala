/**
 * 视频/合集/系列观看进度纯逻辑核心（零 HarmonyOS SDK 依赖，可直接单测）：
 * - 统一规范 BV 号与分 P/番剧键，融合本地续播进度、账号云端历史进度与当前播放实时位置；
 * - 统一判定「已看完」阈值、进度条视觉比例与文案（已看完 / 已看 XX%），对齐「我的」页历史记录风格；
 * - 提供按账号身份隔离的内存级云端/实时进度索引，支持登出/切号自动隔离、删史/清史同步清除与提早终止翻页。
 */

export interface WatchProgressRecord {
  progressSec: number;
  durationSec: number;
  completed: boolean;
  updatedAtMs: number;
  source: 'local' | 'cloud' | 'live';
}

export interface WatchProgressPartSnapshot {
  cid: number;
  record: WatchProgressRecord;
}

/** 在本地与云端候选分 P 中选出最近一次观看的分 P；时间相同优先本地 */
export function resolveLatestWatchedPart(
  localCid: number,
  localRecord: WatchProgressRecord | null,
  cloudCid: number,
  cloudRecord: WatchProgressRecord | null
): WatchProgressPartSnapshot | null {
  let bestCid: number = 0;
  let bestRecord: WatchProgressRecord | null = null;
  let bestTs: number = -1;
  const localValid: boolean = Number.isFinite(localCid) && localCid > 0 && localRecord !== null;
  if (localValid && localRecord !== null) {
    bestCid = Math.floor(localCid);
    bestRecord = localRecord;
    bestTs = Number.isFinite(localRecord.updatedAtMs) && localRecord.updatedAtMs > 0 ? localRecord.updatedAtMs : 0;
  }
  const cloudValid: boolean = Number.isFinite(cloudCid) && cloudCid > 0 && cloudRecord !== null;
  if (cloudValid && cloudRecord !== null) {
    const cloudTs: number = Number.isFinite(cloudRecord.updatedAtMs) && cloudRecord.updatedAtMs > 0
      ? cloudRecord.updatedAtMs
      : 0;
    if (bestRecord === null || cloudTs > bestTs) {
      bestCid = Math.floor(cloudCid);
      bestRecord = cloudRecord;
    }
  }
  return bestRecord !== null && bestCid > 0 ? { cid: bestCid, record: bestRecord } : null;
}

export interface WatchProgressIngestItem {
  bvid: string;
  cid?: number;
  epId?: number;
  progressSec: number;
  durationSec: number;
  completed?: boolean;
  viewAtSec?: number;
}

export interface WatchProgressDisplay {
  hasProgress: boolean;
  completed: boolean;
  progressSec: number;
  durationSec: number;
  /** 0..1 进度条填充比例（未看为 0，部分观看保底 >= minVisibleRatio，已看完为 1） */
  barRatio: number;
  /** 0..100 整型百分比 */
  percent: number;
  /** 简洁状态文案：'' | '已看完' | '已看 XX%' */
  label: string;
}

export interface WatchProgressMergeInput {
  durationSec: number;
  live?: WatchProgressRecord | null;
  local?: WatchProgressRecord | null;
  cloud?: WatchProgressRecord | null;
  embeddedProgressSec?: number;
  embeddedCompleted?: boolean;
  minVisibleRatio?: number;
}

export interface WatchProgressSummary {
  totalCount: number;
  watchedCount: number;
  completedCount: number;
}

export interface ResumeStartDecisionInput {
  /** 外部传入的起播毫秒位置（深链 ?t=、评论空降、笔记跳转、或历史/稍后再看卡片自动带入的进度） */
  explicitStartMs?: number;
  /** explicitStartMs 是否属于卡片自动续播（可被已看完/片尾保护重置为 0），false 表示用户显式指定时间戳 */
  explicitIsAutoResume?: boolean;
  /** 本地断点记录（含 completed 完播标记与 updatedAtMs） */
  local?: WatchProgressRecord | null;
  /** 云端历史/进度索引记录（含 completed 完播标记与 updatedAtMs） */
  cloud?: WatchProgressRecord | null;
  /** 已知视频/当前分 P 时长（毫秒，未知时传 0） */
  durationMs: number;
  /** 是否强制从头起播（如主动切换分 P） */
  forceStartZero?: boolean;
  /** 页内历史栈回退等精确覆盖续播点（>= 0 时生效，-1 表示未指定） */
  overrideResumeMs?: number;
}

export interface ResumeStartDecision {
  /** 最终起播毫秒位置（0 表示从头播放） */
  resumeMs: number;
  /** 是否为自动续播点（拿到真实流时长及 AVPlayer prepared 时须二次校验防片尾残留） */
  isAutoResume: boolean;
  /** 是否已由本地/显式策略拍板，禁止后续异步云端 player/v2 进度回拉覆盖 */
  suppressCloudResume: boolean;
  /** 是否因检测到已看完/贴近片尾而重置为从头播放 */
  restartedFromCompleted: boolean;
}

export interface CloudV2ResumeCheckInput {
  suppressCloudResume: boolean;
  sessionAppliedResumeMs: number;
  cloudPosMs: number;
  cloudCompleted: boolean;
  cloudCid: number;
  currentCid: number;
  isMultiPartVideo: boolean;
  detailLoaded: boolean;
  currentPosMs: number;
  durationMs: number;
  localCompleted: boolean;
  cloudIndexCompleted: boolean;
}

export interface CardResumeStartInput {
  isLive: boolean;
  badgeText: string;
  embeddedProgressSec: number;
  durationSec: number;
  local?: WatchProgressRecord | null;
  cloud?: WatchProgressRecord | null;
}

export const RESUME_MIN_AUTO_MS: number = 3000;

export const EMPTY_WATCH_PROGRESS_DISPLAY: WatchProgressDisplay = {
  hasProgress: false,
  completed: false,
  progressSec: 0,
  durationSec: 0,
  barRatio: 0,
  percent: 0,
  label: ''
};

export const WATCH_PROGRESS_CLOUD_TTL_MS: number = 120000;
const WATCH_PROGRESS_DEFAULT_MIN_BAR: number = 0.06;

/**
 * 归一化视频 BV 号：仅统一前缀 `BV1` 大小写，严格保留 Base58 负载区分大小写。
 */
export function normalizeWatchBvid(raw: string): string {
  const trimmed: string = (raw ?? '').trim();
  if (trimmed === '') {
    return '';
  }
  if (/^bv1/i.test(trimmed)) {
    return 'BV1' + trimmed.substring(3);
  }
  return trimmed;
}

/**
 * 统一判定视频是否已看完：
 * - 显式 completed 标志或 B 站云端 progress === -1 均视为已看完；
 * - 常规视频（>= 30s）：进度 >= 98% 或距片尾 <= 5s 且 >= 92%；
 * - 短视频（< 30s）：进度 >= 98% 或距片尾 <= 1s 且 >= 95%（防止 10s 短视频刚看 5s 就误判已看完）。
 */
export function isWatchProgressCompleted(
  progressSec: number,
  durationSec: number,
  explicitCompleted: boolean = false
): boolean {
  if (explicitCompleted) {
    return true;
  }
  if (Number.isFinite(progressSec) && progressSec < 0) {
    return true;
  }
  if (!Number.isFinite(progressSec) || !Number.isFinite(durationSec) || progressSec <= 0 || durationSec <= 0) {
    return false;
  }
  const ratio: number = progressSec / durationSec;
  if (ratio >= 0.98) {
    return true;
  }
  const remaining: number = durationSec - progressSec;
  if (durationSec >= 30) {
    return remaining <= 5 && ratio >= 0.92;
  }
  return remaining <= 1 && ratio >= 0.95;
}

/**
 * 将单条进度数据转换为标准展示模型（进度条比例 + 百分比 + 文本标签）。
 */
export function resolveWatchProgressDisplay(
  progressSec: number,
  durationSec: number,
  explicitCompleted: boolean = false,
  minVisibleRatio: number = WATCH_PROGRESS_DEFAULT_MIN_BAR
): WatchProgressDisplay {
  const safeDur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
  const safeMinRatio: number = Number.isFinite(minVisibleRatio)
    ? Math.max(0.02, Math.min(0.15, minVisibleRatio))
    : WATCH_PROGRESS_DEFAULT_MIN_BAR;

  if (isWatchProgressCompleted(progressSec, safeDur, explicitCompleted)) {
    const cleanDoneSec: number = safeDur > 0
      ? safeDur
      : (Number.isFinite(progressSec) && progressSec > 0 ? Math.floor(progressSec) : 0);
    return {
      hasProgress: true,
      completed: true,
      progressSec: cleanDoneSec,
      durationSec: safeDur,
      barRatio: 1,
      percent: 100,
      label: '已看完'
    };
  }

  if (!Number.isFinite(progressSec) || progressSec < 1 || safeDur <= 0) {
    return EMPTY_WATCH_PROGRESS_DISPLAY;
  }

  const cleanSec: number = Math.min(safeDur, Math.floor(progressSec));
  const rawRatio: number = Math.max(0, Math.min(1, cleanSec / safeDur));
  const barRatio: number = Math.max(safeMinRatio, Math.min(0.99, rawRatio));
  const percent: number = Math.max(1, Math.min(99, Math.round(rawRatio * 100)));
  return {
    hasProgress: true,
    completed: false,
    progressSec: cleanSec,
    durationSec: safeDur,
    barRatio: barRatio,
    percent: percent,
    label: '已看 ' + String(percent) + '%'
  };
}

function hasRecordSignal(rec: WatchProgressRecord | null | undefined): boolean {
  if (rec === null || rec === undefined) {
    return false;
  }
  return rec.completed || rec.progressSec < 0 || rec.progressSec >= 1;
}

function effectiveDurationForMerge(
  baseDur: number,
  a: WatchProgressRecord | null | undefined,
  b: WatchProgressRecord | null | undefined
): number {
  if (Number.isFinite(baseDur) && baseDur > 0) {
    return Math.floor(baseDur);
  }
  if (a !== null && a !== undefined && Number.isFinite(a.durationSec) && a.durationSec > 0) {
    return Math.floor(a.durationSec);
  }
  if (b !== null && b !== undefined && Number.isFinite(b.durationSec) && b.durationSec > 0) {
    return Math.floor(b.durationSec);
  }
  return 0;
}

/**
 * 合并多源观看进度（实时播控 > 本地最新 vs 云端历史按时间戳仲裁 > 卡片内嵌进度）：
 * - 若实时播控存在有效进度（>= 1s 或已完成），优先展示实时进度；缓冲初始 0s 不覆盖已有进度防闪烁；
 * - 本地与云端并存时：双方均有有效时间戳则较新者胜出（15s 内优先本地，60s 内同会话防时钟偏差回卷）；
 *   缺少本地时间戳的旧版记录则优先已完成态或较大秒数，确保多端已看记录不被陈旧本地零值覆盖。
 */
export function mergeWatchProgressRecords(input: WatchProgressMergeInput): WatchProgressDisplay {
  const minRatio: number = input.minVisibleRatio ?? WATCH_PROGRESS_DEFAULT_MIN_BAR;
  const live: WatchProgressRecord | null = input.live ?? null;
  const local: WatchProgressRecord | null = input.local ?? null;
  const cloud: WatchProgressRecord | null = input.cloud ?? null;

  if (hasRecordSignal(live) && live !== null) {
    const newestOtherTs: number = Math.max(
      local !== null ? local.updatedAtMs : 0,
      cloud !== null ? cloud.updatedAtMs : 0
    );
    if (live.updatedAtMs <= 0 || newestOtherTs <= 0 || live.updatedAtMs + 2000 >= newestOtherTs) {
      const dur: number = effectiveDurationForMerge(input.durationSec, live, local ?? cloud);
      return resolveWatchProgressDisplay(live.progressSec, dur, live.completed, minRatio);
    }
  }

  let winner: WatchProgressRecord | null = null;
  const hasLocal: boolean = hasRecordSignal(local);
  const hasCloud: boolean = hasRecordSignal(cloud);
  if (hasLocal && hasCloud && local !== null && cloud !== null) {
    if (local.updatedAtMs > 0 && cloud.updatedAtMs > 0) {
      const cloudLeadMs: number = cloud.updatedAtMs - local.updatedAtMs;
      if (cloudLeadMs <= 15000) {
        // 本地最新或 15s 服务端缓存/时钟偏差窗口内：优先本地
        winner = local;
      } else if (cloudLeadMs <= 60000) {
        // 同一次观看会话（60s 内）遇轻微端云时钟偏差时，防止低进度云端缓存回卷本地已完成/更高进度
        if (local.completed && !cloud.completed) {
          winner = local;
        } else if (cloud.completed && !local.completed) {
          winner = cloud;
        } else {
          winner = cloud.progressSec >= local.progressSec ? cloud : local;
        }
      } else {
        winner = cloud;
      }
    } else if (local.updatedAtMs > 0) {
      winner = local;
    } else if (cloud.completed && !local.completed) {
      winner = cloud;
    } else if (local.completed && !cloud.completed) {
      winner = local;
    } else {
      winner = cloud.progressSec > local.progressSec ? cloud : local;
    }
  } else if (hasLocal && local !== null) {
    winner = local;
  } else if (hasCloud && cloud !== null) {
    winner = cloud;
  }

  if (winner !== null) {
    const dur: number = effectiveDurationForMerge(input.durationSec, winner, local ?? cloud);
    return resolveWatchProgressDisplay(winner.progressSec, dur, winner.completed, minRatio);
  }

  const embSec: number = input.embeddedProgressSec ?? 0;
  const embDone: boolean = input.embeddedCompleted === true;
  if (embDone || embSec < 0 || embSec >= 1) {
    return resolveWatchProgressDisplay(embSec, input.durationSec, embDone, minRatio);
  }
  return EMPTY_WATCH_PROGRESS_DISPLAY;
}

/** 将 0..1 进度比例格式化为 ArkUI 百分比宽度字符串（保留 1 位小数，避免浮点长尾）。 */
export function formatWatchProgressPercentWidth(barRatio: number): string {
  if (!Number.isFinite(barRatio) || barRatio <= 0) {
    return '0%';
  }
  const clamped: number = Math.max(0, Math.min(1, barRatio));
  const pct: number = Math.round(clamped * 1000) / 10;
  return String(pct) + '%';
}

/** 汇总合集已看/已看完集数。 */
export function countWatchedDisplays(displays: WatchProgressDisplay[]): WatchProgressSummary {
  let watched: number = 0;
  let completed: number = 0;
  for (let i = 0; i < displays.length; i++) {
    const d: WatchProgressDisplay = displays[i];
    if (d.hasProgress) {
      watched += 1;
      if (d.completed) {
        completed += 1;
      }
    }
  }
  return {
    totalCount: displays.length,
    watchedCount: watched,
    completedCount: completed
  };
}

/** 生成选集弹窗副标题文案（未看任何集时保持原文案不变；有观看记录时附加已看进度摘要）。 */
export function formatSeasonWatchedHeader(
  currentIdx: number,
  totalCount: number,
  watchedCount: number,
  completedCount: number = 0
): string {
  const safeTotal: number = Math.max(0, Math.floor(totalCount));
  const safeCur: number = safeTotal > 0 ? Math.max(1, Math.min(safeTotal, Math.floor(currentIdx) + 1)) : 0;
  const base: string = '当前播放第 ' + String(safeCur) + ' / ' + String(safeTotal) + ' 集';
  const safeWatched: number = Math.max(0, Math.min(safeTotal, Math.floor(watchedCount)));
  const safeDone: number = Math.max(0, Math.min(safeWatched, Math.floor(completedCount)));
  if (safeWatched <= 0) {
    return base;
  }
  if (safeDone >= safeTotal && safeTotal > 0) {
    return base + ' · 全部已看完';
  }
  return base + ' · 已看 ' + String(safeWatched) + ' 集';
}

/**
 * 统一判定某个待续播毫秒位置是否属于「已看完或贴近片尾，应当直接从头重播」：
 * - 显式 completed 标记（本地 `__done_` / 云端 `-1` / 卡片 `已看完`）即使时长暂未知（durationMs <= 0）也无条件返回 true；
 * - 已知时长时：已越过/贴齐片尾，或命中全站统一的 `isWatchProgressCompleted` 完播阈值（含长视频 >= 98%），
 *   或常规视频（>= 30s）距片尾 <= 5s、短视频（10s..30s）距片尾 <= 3s / >= 95%、极短视频（< 10s）距片尾 <= 2s / >= 85%，均返回 true。
 */
export function isResumePositionCompleted(
  posMs: number,
  durationMs: number,
  explicitCompleted: boolean = false
): boolean {
  if (explicitCompleted) {
    return true;
  }
  if (!Number.isFinite(posMs)) {
    return false;
  }
  if (posMs < 0) {
    return true;
  }
  if (posMs <= 0) {
    return false;
  }
  if (!Number.isFinite(durationMs) || durationMs <= 0) {
    return false;
  }
  if (posMs >= durationMs) {
    return true;
  }
  if (isWatchProgressCompleted(posMs / 1000, durationMs / 1000, false)) {
    return true;
  }
  const remainingMs: number = durationMs - posMs;
  if (durationMs >= 30000) {
    return remainingMs <= 5000;
  }
  if (durationMs >= 10000) {
    return remainingMs <= 3000 || (posMs / durationMs) >= 0.95;
  }
  return remainingMs <= 2000 || (posMs / durationMs) >= 0.85;
}

function selectAuthoritativeProgressRecord(
  local: WatchProgressRecord | null,
  cloud: WatchProgressRecord | null
): WatchProgressRecord | null {
  const hasLocal: boolean = hasRecordSignal(local);
  const hasCloud: boolean = hasRecordSignal(cloud);
  if (hasLocal && hasCloud && local !== null && cloud !== null) {
    if (local.updatedAtMs > 0 && cloud.updatedAtMs > 0) {
      const cloudLeadMs: number = cloud.updatedAtMs - local.updatedAtMs;
      if (cloudLeadMs <= 15000) {
        return local;
      }
      if (cloudLeadMs <= 60000) {
        if (local.completed && !cloud.completed) {
          return local;
        }
        if (cloud.completed && !local.completed) {
          return cloud;
        }
        return cloud.progressSec >= local.progressSec ? cloud : local;
      }
      return cloud;
    }
    if (local.updatedAtMs > 0) {
      return local;
    }
    if (local.completed && !cloud.completed) {
      return local;
    }
    if (cloud.completed && !local.completed) {
      return cloud;
    }
    return cloud.progressSec > local.progressSec ? cloud : local;
  }
  if (hasLocal && local !== null) {
    return local;
  }
  if (hasCloud && cloud !== null) {
    return cloud;
  }
  return null;
}

/**
 * 统一仲裁起播续播位置（覆盖普通点播、番剧、分 P 切换、历史栈回退与外部时间戳跳转）：
 * - 强制从头 / 页内历史回退覆盖 / 外部显式时间戳（非自动续播）各自按优先级直出并禁止云端二次回拉；
 * - 自动续播严格按时间戳仲裁本地与云端记录：只要胜出记录已看完或贴近片尾，立即重置为 0 并锁定 `suppressCloudResume = true`，
 *   杜绝已看完的视频在 `durationMs === 0`、多分 P 总时长偏大或异步 `player/v2` 回包时被拉回片尾。
 */
export function resolveInitialResumeDecision(input: ResumeStartDecisionInput): ResumeStartDecision {
  const durMs: number = Number.isFinite(input.durationMs) && input.durationMs > 0
    ? Math.floor(input.durationMs)
    : 0;
  if (input.forceStartZero === true) {
    return {
      resumeMs: 0,
      isAutoResume: false,
      suppressCloudResume: true,
      restartedFromCompleted: false
    };
  }
  if (input.overrideResumeMs !== undefined && Number.isFinite(input.overrideResumeMs) && input.overrideResumeMs >= 0) {
    const ovMs: number = Math.floor(input.overrideResumeMs);
    return {
      resumeMs: ovMs,
      isAutoResume: false,
      suppressCloudResume: true,
      restartedFromCompleted: false
    };
  }
  const hasExplicitPos: boolean = input.explicitStartMs !== undefined &&
    Number.isFinite(input.explicitStartMs) &&
    input.explicitStartMs > 0;
  if (hasExplicitPos && input.explicitIsAutoResume !== true) {
    return {
      resumeMs: Math.floor(input.explicitStartMs as number),
      isAutoResume: false,
      suppressCloudResume: true,
      restartedFromCompleted: false
    };
  }

  const local: WatchProgressRecord | null = input.local ?? null;
  const cloud: WatchProgressRecord | null = input.cloud ?? null;
  const winner: WatchProgressRecord | null = selectAuthoritativeProgressRecord(local, cloud);
  if (winner !== null) {
    const effDurMs: number = durMs > 0
      ? durMs
      : (Number.isFinite(winner.durationSec) && winner.durationSec > 0 ? Math.floor(winner.durationSec * 1000) : 0);
    const winnerPosMs: number = winner.progressSec < 0 ? -1 : Math.floor(winner.progressSec * 1000);
    if (isResumePositionCompleted(winnerPosMs, effDurMs, winner.completed)) {
      return {
        resumeMs: 0,
        isAutoResume: false,
        suppressCloudResume: true,
        restartedFromCompleted: true
      };
    }
    if (winnerPosMs >= RESUME_MIN_AUTO_MS) {
      return {
        resumeMs: winnerPosMs,
        isAutoResume: true,
        suppressCloudResume: true,
        restartedFromCompleted: false
      };
    }
    if (!hasExplicitPos) {
      return {
        resumeMs: 0,
        isAutoResume: false,
        suppressCloudResume: false,
        restartedFromCompleted: false
      };
    }
  }

  if (hasExplicitPos && input.explicitIsAutoResume === true) {
    const candMs: number = Math.floor(input.explicitStartMs as number);
    if (isResumePositionCompleted(candMs, durMs, false)) {
      return {
        resumeMs: 0,
        isAutoResume: false,
        suppressCloudResume: true,
        restartedFromCompleted: true
      };
    }
    if (candMs >= RESUME_MIN_AUTO_MS) {
      return {
        resumeMs: candMs,
        isAutoResume: true,
        suppressCloudResume: true,
        restartedFromCompleted: false
      };
    }
  }

  return {
    resumeMs: 0,
    isAutoResume: false,
    suppressCloudResume: false,
    restartedFromCompleted: false
  };
}

/**
 * 拿到流元数据真实时长（stream.durationMs）或原生 AVPlayer.duration 后对起播 seek 做终态校验：
 * - 自动续播命中已看完/片尾区间时强制归零，彻底消除「多 P 总时长 > 当前 P 时长」「API 时长比流多几秒」「历史旧进度缺 `__done_`」导致的片尾播一秒；
 * - 显式时间戳/播中自愈若越界或落在末尾 500ms 内，钳制到 `actualDurationMs - 1000`（极短视频归零），避免原生直接触发瞬时 EOF。
 */
export function reconcileResumeWithActualDuration(
  resumeMs: number,
  actualDurationMs: number,
  isAutoResume: boolean
): number {
  if (!Number.isFinite(resumeMs) || resumeMs <= 0) {
    return 0;
  }
  const cleanPos: number = Math.floor(resumeMs);
  if (!Number.isFinite(actualDurationMs) || actualDurationMs <= 0) {
    return cleanPos;
  }
  const cleanDur: number = Math.floor(actualDurationMs);
  if (isAutoResume) {
    return isResumePositionCompleted(cleanPos, cleanDur, false) ? 0 : cleanPos;
  }
  if (cleanPos >= cleanDur - 500) {
    return cleanDur <= 1500 ? 0 : Math.max(0, cleanDur - 1000);
  }
  return cleanPos;
}

/**
 * 判定异步返回的 B 站 `/x/player/wbi/v2` 云端断点（`last_play_time`）是否允许执行二次 seek：
 * - 本地或云端索引已标记完播、`suppressCloudResume` 已置位、或视频真实时长暂未知（durationMs <= 0）时一律拒绝，
 *   防止未加载完时长时把片尾或陈旧心跳误拉到结尾；
 * - 命中 `isResumePositionCompleted`（含 >= 98% 或距片尾 <= 5s）一律拒绝。
 */
export function shouldApplyCloudV2Resume(input: CloudV2ResumeCheckInput): boolean {
  if (input.suppressCloudResume || input.sessionAppliedResumeMs !== 0) {
    return false;
  }
  if (input.cloudCompleted || input.localCompleted || input.cloudIndexCompleted) {
    return false;
  }
  if (!Number.isFinite(input.cloudPosMs) || input.cloudPosMs <= RESUME_MIN_AUTO_MS) {
    return false;
  }
  if (!Number.isFinite(input.currentPosMs) || input.currentPosMs >= 4000) {
    return false;
  }
  if (!Number.isFinite(input.durationMs) || input.durationMs <= 0) {
    return false;
  }
  const cidMatched: boolean = input.isMultiPartVideo
    ? (input.cloudCid > 0 && input.cloudCid === input.currentCid)
    : (!input.detailLoaded
      ? (input.cloudCid > 0 && input.cloudCid === input.currentCid)
      : (input.cloudCid <= 0 || input.cloudCid === input.currentCid));
  if (!cidMatched) {
    return false;
  }
  if (isResumePositionCompleted(input.cloudPosMs, input.durationMs, false)) {
    return false;
  }
  return true;
}

/**
 * 按真实度优先级解析当前播放分 P 的有效时长（毫秒），供 `player/v2` 云端续播与分 P 校验复用：
 * 播放器状态时长 > AVPlayer 原生时长 > 流媒体元数据时长 > 当前分 P 时长 > 单 P 详情总时长（多 P 绝不误用总时长）。
 */
export function resolveEffectiveVideoPartDurationMs(
  stateDurMs: number,
  avDurMs: number,
  streamDurMs: number,
  partDurSec: number,
  detailDurSec: number,
  detailPageCount: number
): number {
  if (Number.isFinite(stateDurMs) && stateDurMs > 0) {
    return Math.floor(stateDurMs);
  }
  if (Number.isFinite(avDurMs) && avDurMs > 0) {
    return Math.floor(avDurMs);
  }
  if (Number.isFinite(streamDurMs) && streamDurMs > 0) {
    return Math.floor(streamDurMs);
  }
  if (Number.isFinite(partDurSec) && partDurSec > 0) {
    return Math.floor(partDurSec * 1000);
  }
  if (detailPageCount <= 1 && Number.isFinite(detailDurSec) && detailDurSec > 0) {
    return Math.floor(detailDurSec * 1000);
  }
  return 0;
}

/**
 * 历史记录 / 稍后再看 / 合集卡片点击进播放页时的统一自动续播起点解析：
 * - 任一权威源已标记「已看完」或命中片尾阈值时返回 undefined（进播放页自动从 00:00 重播）。
 */
export function resolveCardResumeStartMs(input: CardResumeStartInput): number | undefined {
  if (input.isLive) {
    return undefined;
  }
  if (input.badgeText === '已看完' || (Number.isFinite(input.embeddedProgressSec) && input.embeddedProgressSec < 0)) {
    return undefined;
  }
  const durMs: number = Number.isFinite(input.durationSec) && input.durationSec > 0
    ? Math.floor(input.durationSec * 1000)
    : 0;
  const embMs: number | undefined = Number.isFinite(input.embeddedProgressSec) && input.embeddedProgressSec > 0
    ? Math.round(input.embeddedProgressSec * 1000)
    : undefined;
  const decision: ResumeStartDecision = resolveInitialResumeDecision({
    explicitStartMs: embMs,
    explicitIsAutoResume: true,
    local: input.local ?? null,
    cloud: input.cloud ?? null,
    durationMs: durMs
  });
  return decision.resumeMs > 0 ? decision.resumeMs : undefined;
}

function recordEquals(a: WatchProgressRecord | undefined, b: WatchProgressRecord): boolean {
  if (a === undefined) {
    return false;
  }
  return a.completed === b.completed &&
    Math.abs(a.progressSec - b.progressSec) < 1 &&
    a.durationSec === b.durationSec &&
    a.source === b.source &&
    Math.abs(a.updatedAtMs - b.updatedAtMs) < 1500;
}

/**
 * 按账号身份隔离的内存级云端/实时观看进度索引（零 SDK 依赖，支持 LRU 封顶与单测）：
 * - `cloudByKey` 存储来自 B 站历史记录/稍后再看/player-v2 的云端进度；
 * - `liveByKey` 存储当前播放会话的实时播控快照（开合集面板即时可见，不等待 12s 心跳周期）；
 * - 登出或切换账号时按 identity 自动隔离并清空旧账号云端记录，防止跨账号串台。
 */
export class WatchProgressMemoryIndex {
  private readonly maxEntries: number;
  private boundIdentity: string = '';
  private cloudByKey: Map<string, WatchProgressRecord> = new Map<string, WatchProgressRecord>();
  private liveByKey: Map<string, WatchProgressRecord> = new Map<string, WatchProgressRecord>();
  private lastCloudSyncAtMs: number = 0;

  constructor(maxEntries: number = 1200) {
    this.maxEntries = Math.max(100, Math.floor(maxEntries));
  }

  private ensureIdentity(identity: string): void {
    const cleanId: string = (identity ?? '').trim();
    if (this.boundIdentity !== cleanId) {
      this.boundIdentity = cleanId;
      this.cloudByKey.clear();
      this.liveByKey.clear();
      this.lastCloudSyncAtMs = 0;
    }
  }

  private putCapped(map: Map<string, WatchProgressRecord>, key: string, rec: WatchProgressRecord): boolean {
    const prev: WatchProgressRecord | undefined = map.get(key);
    if (recordEquals(prev, rec)) {
      return false;
    }
    if (prev !== undefined) {
      map.delete(key);
    }
    map.set(key, rec);
    while (map.size > this.maxEntries) {
      const first: IteratorResult<string> = map.keys().next();
      if (first.done) {
        break;
      }
      map.delete(first.value);
    }
    return true;
  }

  private buildKeys(bvid: string, cid: number = 0, epId: number = 0): string[] {
    const keys: string[] = [];
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    if (normBv !== '' && cleanCid > 0) {
      keys.push(normBv + ':' + String(cleanCid));
    }
    if (normBv !== '') {
      keys.push(normBv);
    }
    if (cleanEp > 0) {
      keys.push('ep:' + String(cleanEp));
    }
    return keys;
  }

  clearAll(): void {
    this.boundIdentity = '';
    this.cloudByKey.clear();
    this.liveByKey.clear();
    this.lastCloudSyncAtMs = 0;
  }

  clearLiveOnly(): void {
    this.liveByKey.clear();
  }

  ingestCloudItems(identity: string, items: WatchProgressIngestItem[], nowMs: number = Date.now()): boolean {
    this.ensureIdentity(identity);
    let changed: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const it: WatchProgressIngestItem = items[i];
      const keys: string[] = this.buildKeys(it.bvid, it.cid ?? 0, it.epId ?? 0);
      if (keys.length === 0) {
        continue;
      }
      const dur: number = Number.isFinite(it.durationSec) && it.durationSec > 0 ? Math.floor(it.durationSec) : 0;
      const done: boolean = isWatchProgressCompleted(it.progressSec, dur, it.completed === true);
      const sec: number = done
        ? (dur > 0 ? dur : Math.max(0, Math.floor(it.progressSec)))
        : (Number.isFinite(it.progressSec) && it.progressSec > 0 ? Math.floor(it.progressSec) : 0);
      if (!done && sec < 1) {
        continue;
      }
      const tsMs: number = (it.viewAtSec !== undefined && Number.isFinite(it.viewAtSec) && it.viewAtSec > 0)
        ? Math.floor(it.viewAtSec * 1000)
        : Math.floor(nowMs);
      const rec: WatchProgressRecord = {
        progressSec: sec,
        durationSec: dur,
        completed: done,
        updatedAtMs: tsMs,
        source: 'cloud'
      };
      for (let k = 0; k < keys.length; k++) {
        const key: string = keys[k];
        const prev: WatchProgressRecord | undefined = this.cloudByKey.get(key);
        // 云端历史按新旧分页拉取：避免旧页的历史覆盖新页刚写入的同一视频记录
        if (prev !== undefined && prev.updatedAtMs > 0 && tsMs > 0 && tsMs < prev.updatedAtMs) {
          continue;
        }
        if (this.putCapped(this.cloudByKey, key, rec)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  updateLive(
    identity: string,
    bvid: string,
    cid: number,
    progressSec: number,
    durationSec: number,
    completed: boolean,
    nowMs: number = Date.now(),
    epId: number = 0
  ): boolean {
    this.ensureIdentity(identity);
    const keys: string[] = this.buildKeys(bvid, cid, epId);
    if (keys.length === 0) {
      return false;
    }
    const dur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
    const done: boolean = isWatchProgressCompleted(progressSec, dur, completed);
    const sec: number = done
      ? (dur > 0 ? dur : Math.max(1, Math.floor(progressSec)))
      : (Number.isFinite(progressSec) && progressSec >= 1 ? Math.floor(progressSec) : 0);
    if (!done && sec < 1) {
      return false;
    }
    const rec: WatchProgressRecord = {
      progressSec: sec,
      durationSec: dur,
      completed: done,
      updatedAtMs: Math.floor(nowMs),
      source: 'live'
    };
    // 实时槽仅承载当前活跃播放会话，切视频时替换旧槽防陈旧 live 记录掩盖更新后的云端历史
    this.liveByKey.clear();
    let changed: boolean = false;
    for (let k = 0; k < keys.length; k++) {
      if (this.putCapped(this.liveByKey, keys[k], rec)) {
        changed = true;
      }
    }
    return changed;
  }

  removeEntry(identity: string, bvid: string, epId: number = 0): boolean {
    this.ensureIdentity(identity);
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    let removed: boolean = false;
    const prefix: string = normBv !== '' ? (normBv + ':') : '';
    const epKey: string = cleanEp > 0 ? ('ep:' + String(cleanEp)) : '';

    const pruneMap = (map: Map<string, WatchProgressRecord>): void => {
      const toDel: string[] = [];
      map.forEach((_val: WatchProgressRecord, key: string) => {
        if ((normBv !== '' && (key === normBv || key.startsWith(prefix))) || (epKey !== '' && key === epKey)) {
          toDel.push(key);
        }
      });
      for (let i = 0; i < toDel.length; i++) {
        map.delete(toDel[i]);
        removed = true;
      }
    };
    pruneMap(this.cloudByKey);
    pruneMap(this.liveByKey);
    return removed;
  }

  lookupCloud(
    identity: string,
    bvid: string,
    cid: number = 0,
    epId: number = 0,
    strictCid: boolean = false
  ): WatchProgressRecord | null {
    this.ensureIdentity(identity);
    return this.lookupInMap(this.cloudByKey, bvid, cid, epId, strictCid);
  }

  lookupLive(
    identity: string,
    bvid: string,
    cid: number = 0,
    epId: number = 0,
    strictCid: boolean = false
  ): WatchProgressRecord | null {
    this.ensureIdentity(identity);
    return this.lookupInMap(this.liveByKey, bvid, cid, epId, strictCid);
  }

  /**
   * 返回某视频当前索引中最近一次观看的分 P 快照（实时槽优先于同时间戳的云端记录）；
   * 仅扫描 `bvid:cid` 复合键，避免把单键整体进度误当成某个分 P。
   */
  lookupLatestPart(identity: string, bvid: string): WatchProgressPartSnapshot | null {
    this.ensureIdentity(identity);
    const normBv: string = normalizeWatchBvid(bvid);
    if (normBv === '') {
      return null;
    }
    const prefix: string = normBv + ':';
    let bestCid: number = 0;
    let bestRecord: WatchProgressRecord | null = null;
    let bestTs: number = -1;
    const scan = (map: Map<string, WatchProgressRecord>): void => {
      map.forEach((rec: WatchProgressRecord, key: string) => {
        if (!key.startsWith(prefix) || key.length <= prefix.length) {
          return;
        }
        const suffix: string = key.substring(prefix.length);
        if (suffix.indexOf(':') >= 0) {
          return;
        }
        const cid: number = Number(suffix);
        if (!Number.isFinite(cid) || cid <= 0 || Math.floor(cid) !== cid) {
          return;
        }
        const ts: number = Number.isFinite(rec.updatedAtMs) && rec.updatedAtMs > 0 ? rec.updatedAtMs : 0;
        if (bestRecord === null || ts > bestTs) {
          bestCid = cid;
          bestRecord = rec;
          bestTs = ts;
        }
      });
    };
    scan(this.liveByKey);
    scan(this.cloudByKey);
    return bestRecord !== null ? { cid: bestCid, record: bestRecord } : null;
  }

  private lookupInMap(
    map: Map<string, WatchProgressRecord>,
    bvid: string,
    cid: number,
    epId: number,
    strictCid: boolean
  ): WatchProgressRecord | null {
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    if (normBv !== '' && cleanCid > 0) {
      const byPart: WatchProgressRecord | undefined = map.get(normBv + ':' + String(cleanCid));
      if (byPart !== undefined) {
        return byPart;
      }
      if (strictCid) {
        return null;
      }
    }
    if (cleanEp > 0) {
      const byEp: WatchProgressRecord | undefined = map.get('ep:' + String(cleanEp));
      if (byEp !== undefined) {
        return byEp;
      }
    }
    if (normBv !== '') {
      const byBv: WatchProgressRecord | undefined = map.get(normBv);
      if (byBv !== undefined) {
        return byBv;
      }
    }
    return null;
  }

  hasAllTargets(identity: string, bvids: string[]): boolean {
    this.ensureIdentity(identity);
    if (bvids.length === 0) {
      return true;
    }
    let validCount: number = 0;
    for (let i = 0; i < bvids.length; i++) {
      const k: string = normalizeWatchBvid(bvids[i]);
      if (k === '') {
        continue;
      }
      validCount += 1;
      if (!this.cloudByKey.has(k)) {
        return false;
      }
    }
    return validCount > 0;
  }

  shouldSyncCloud(
    identity: string,
    targetBvids: string[],
    nowMs: number = Date.now(),
    ttlMs: number = WATCH_PROGRESS_CLOUD_TTL_MS
  ): boolean {
    this.ensureIdentity(identity);
    if (this.lastCloudSyncAtMs <= 0) {
      return true;
    }
    if ((nowMs - this.lastCloudSyncAtMs) >= ttlMs) {
      return !this.hasAllTargets(identity, targetBvids);
    }
    return false;
  }

  markCloudSyncDone(identity: string, nowMs: number = Date.now()): void {
    this.ensureIdentity(identity);
    this.lastCloudSyncAtMs = Math.floor(nowMs);
  }

  /** 返回当前账号已缓存的云端与实时观看 BV 列表（自动剔除分 P 复合键与番剧 ep 键，供信息流与 Story 跨端去重使用） */
  getKnownBvids(identity: string): string[] {
    const cleanId: string = (identity ?? '').trim();
    if (cleanId === '' || this.boundIdentity !== cleanId) {
      return [];
    }
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    const collectFrom = (map: Map<string, WatchProgressRecord>): void => {
      map.forEach((_rec: WatchProgressRecord, key: string) => {
        if (key === '' || key.indexOf(':') >= 0) {
          return;
        }
        const norm: string = normalizeWatchBvid(key);
        if (norm !== '' && !seen.has(norm)) {
          seen.add(norm);
          out.push(norm);
        }
      });
    };
    collectFrom(this.cloudByKey);
    collectFrom(this.liveByKey);
    return out;
  }

  size(): number {
    return this.cloudByKey.size;
  }
}

export const sharedWatchProgressIndex: WatchProgressMemoryIndex = new WatchProgressMemoryIndex();
