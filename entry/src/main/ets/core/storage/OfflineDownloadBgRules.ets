/**
 * 离线缓存后台下载（HarmonyOS DATA_TRANSFER 长时任务 + 实况窗进度通知）与多长时任务并发隔离纯逻辑规则模块
 * （零 HarmonyOS SDK 依赖，可直接在 Node 回归单测中验证）：
 * 1. 定义「后台离线缓存」设置默认值、归一化与设置页/下载浮层提示文案；
 * 2. 按通道（audio vs data_transfer）隔离长时任务查询、事件分发与按 ID 精确停机策略，杜绝音频后台播放与离线下载互相误杀；
 * 3. 统一计算单集/多 P 批量总进度、安全截断实况窗 downloadTemplate 文案、节流与 45s 心跳保活门控，规避系统 10 分钟无进度自动撤单。
 */

export const BG_OFFLINE_DOWNLOAD_DEFAULT: boolean = true;

export const OFFLINE_BG_PROGRESS_MIN_INTERVAL_MS: number = 900;
export const OFFLINE_BG_PROGRESS_HEARTBEAT_MS: number = 45000;
export const OFFLINE_UI_TICK_MIN_INTERVAL_MS: number = 300;
export const OFFLINE_LIVE_VIEW_TYPE_CODE_DATA_TRANSFER: number = 8;
export const OFFLINE_LIVE_VIEW_TEMPLATE_NAME: string = 'downloadTemplate';

export type BgTaskChannel = 'audio' | 'data_transfer';

export type BgTaskEventTarget = BgTaskChannel | 'both_unknown' | 'none';

export type BgTaskStopStrategy = 'stop_by_id' | 'stop_all' | 'skip';

export type OfflineTransferStage = 'queued' | 'downloading' | 'muxing' | 'exporting';

export interface BgTaskSnapshotLite {
  continuousTaskId: number;
  notificationId: number;
  backgroundModes: string[];
  suspendState: boolean;
}

export interface OfflineDownloadProgressInput {
  currentProgress: number;
  completedCount: number;
  remainingCount: number;
  stage: OfflineTransferStage;
}

export interface OfflineDownloadNotificationInput {
  itemTitle: string;
  qualityLabel: string;
  currentProgress: number;
  completedCount: number;
  remainingCount: number;
  speedBytesPerSec: number;
  stage: OfflineTransferStage;
}

export interface OfflineDownloadNotificationPayload {
  templateTitle: string;
  templateFileName: string;
  progressValue: number;
  liveViewTitle: string;
  liveViewText: string;
}

export interface DownloadNotificationThrottleInput {
  hasPublishedOnce: boolean;
  nowMs: number;
  lastPublishMs: number;
  lastProgress: number;
  nextProgress: number;
  lastStage: string;
  nextStage: string;
  lastTitle: string;
  nextTitle: string;
  force: boolean;
}

export function normalizeBgOfflineDownload(raw: boolean | undefined): boolean {
  return raw !== false;
}

export function formatBgOfflineDownloadSubtitle(enabled: boolean): string {
  return enabled
    ? '切后台或息屏时通过系统数据传输任务继续缓存，并在通知栏显示实时进度'
    : '已关闭：离线缓存仅在前台亮屏期间进行，切后台或息屏后可能被系统暂停';
}

export function formatBgOfflineDownloadToast(enabled: boolean): string {
  return enabled
    ? '已开启后台离线缓存：切后台或息屏时将继续下载'
    : '已关闭后台离线缓存：后续仅在前台进行缓存';
}

export function formatOfflineQueueBgBadge(enabled: boolean, bgTaskActive: boolean): string {
  if (!enabled) {
    return '仅前台缓存 · 点此开启后台下载';
  }
  if (bgTaskActive) {
    return '已开启后台下载 · 可直接切后台或息屏';
  }
  return '支持后台与息屏继续缓存';
}

/**
 * 判定 ContinuousTaskInfo.backgroundModes 是否属于指定业务通道（音频播控 vs 数据传输）。
 * 兼容 HarmonyOS 不同版本返回的字符串配置项（audioPlayback / dataTransfer）或数字字符串枚举值。
 */
export function matchesBgTaskChannel(backgroundModes: string[] | undefined, channel: BgTaskChannel): boolean {
  if (backgroundModes === undefined || backgroundModes.length === 0) {
    return false;
  }
  for (let i = 0; i < backgroundModes.length; i++) {
    const norm: string = String(backgroundModes[i] ?? '').trim().toLowerCase();
    if (norm === '') {
      continue;
    }
    if (channel === 'audio') {
      if (norm === 'audioplayback' ||
        norm === 'audio_playback' ||
        norm === 'mode_audio_playback' ||
        norm === 'avplaybackandrecord' ||
        norm === 'mode_av_playback_and_record' ||
        norm === '2' ||
        norm === '12') {
        return true;
      }
    } else {
      if (norm === 'datatransfer' ||
        norm === 'data_transfer' ||
        norm === 'mode_data_transfer' ||
        norm === '1') {
        return true;
      }
    }
  }
  return false;
}

export function filterContinuousTasksForChannel(
  tasks: BgTaskSnapshotLite[],
  channel: BgTaskChannel
): BgTaskSnapshotLite[] {
  const out: BgTaskSnapshotLite[] = [];
  for (let i = 0; i < tasks.length; i++) {
    const t: BgTaskSnapshotLite = tasks[i];
    if (matchesBgTaskChannel(t.backgroundModes, channel)) {
      out.push(t);
    }
  }
  return out;
}

/**
 * 进程级单订阅监听（continuousTaskCancel / Suspend / Active）按 continuousTaskId 精确路由至对应通道：
 * - 当事件携带合法 taskId (>0) 时仅命中对应通道；不匹配任何已登记 ID 时返回 'none'，绝不误伤兄弟通道；
 * - 当事件未携带有效 ID (<=0) 时仅在单通道独活时定向路由，双通道共存返回 'both_unknown' 由各通道自行查询核验。
 */
export function resolveContinuousTaskEventTarget(
  eventTaskId: number,
  audioTaskId: number,
  dataTransferTaskId: number
): BgTaskEventTarget {
  const safeEvt: number = Number.isFinite(eventTaskId) ? Math.floor(eventTaskId) : -1;
  const safeAudio: number = Number.isFinite(audioTaskId) ? Math.floor(audioTaskId) : -1;
  const safeData: number = Number.isFinite(dataTransferTaskId) ? Math.floor(dataTransferTaskId) : -1;

  if (safeEvt > 0) {
    if (safeAudio > 0 && safeEvt === safeAudio) {
      return 'audio';
    }
    if (safeData > 0 && safeEvt === safeData) {
      return 'data_transfer';
    }
    return 'none';
  }
  if (safeAudio > 0 && safeData <= 0) {
    return 'audio';
  }
  if (safeData > 0 && safeAudio <= 0) {
    return 'data_transfer';
  }
  if (safeAudio > 0 && safeData > 0) {
    return 'both_unknown';
  }
  return 'none';
}

/**
 * 决定停止某通道长时任务的底层策略：
 * - 已知本通道 continuousTaskId (>0) 时强制按 ID 精确停止（stopBackgroundRunning(ctx, id)）；
 * - 若 ID 未知但兄弟通道正在运行，严禁调用无参 stopBackgroundRunning(ctx) 误杀兄弟通道，返回 'skip'（需按查询结果逐 ID 清理）；
 * - 仅当无兄弟通道活跃且本通道确实需要兜底全清时允许 'stop_all'。
 */
export function resolveBgTaskStopStrategy(
  targetTaskId: number,
  hasSiblingActiveTask: boolean
): BgTaskStopStrategy {
  if (Number.isFinite(targetTaskId) && Math.floor(targetTaskId) > 0) {
    return 'stop_by_id';
  }
  if (hasSiblingActiveTask) {
    return 'skip';
  }
  return 'stop_all';
}

export function shouldAcquireDataTransferForDownload(
  bgOfflineDownloadEnabled: boolean,
  activeLeaseCount: number
): boolean {
  return bgOfflineDownloadEnabled && Number.isFinite(activeLeaseCount) && activeLeaseCount > 0;
}

export function shouldReacquireDataTransferOnBackgroundTransition(
  bgOfflineDownloadEnabled: boolean,
  activeLeaseCount: number,
  isTaskRunning: boolean,
  isTaskSuspended: boolean,
  userCanceledInCurrentRun: boolean
): boolean {
  if (!bgOfflineDownloadEnabled || !Number.isFinite(activeLeaseCount) || activeLeaseCount <= 0) {
    return false;
  }
  if (userCanceledInCurrentRun) {
    return false;
  }
  return !isTaskRunning || isTaskSuspended;
}

/**
 * 计算实时进度环百分比（严格收束在 0..99 之间，避免批量下载首集完成时误报 100 导致进度环提前消失）。
 */
export function computeOverallOfflineDownloadProgress(input: OfflineDownloadProgressInput): number {
  const safeCurRaw: number = Number.isFinite(input.currentProgress) ? Math.floor(input.currentProgress) : 0;
  let safeCur: number = Math.max(0, Math.min(99, safeCurRaw));
  if (input.stage === 'muxing') {
    safeCur = Math.max(96, Math.min(99, safeCur));
  }
  const done: number = Number.isFinite(input.completedCount) && input.completedCount > 0
    ? Math.floor(input.completedCount)
    : 0;
  const remain: number = Number.isFinite(input.remainingCount) && input.remainingCount > 0
    ? Math.floor(input.remainingCount)
    : 0;
  const totalItems: number = done + 1 + remain;
  if (totalItems <= 1) {
    return safeCur;
  }
  const overall: number = Math.floor(((done * 100) + safeCur) / totalItems);
  return Math.max(0, Math.min(99, overall));
}

function clampTextLength(raw: string, maxChars: number): string {
  const clean: string = raw.replace(/[\r\n\t]+/g, ' ').trim();
  if (clean.length <= maxChars) {
    return clean;
  }
  if (maxChars <= 1) {
    return clean.slice(0, Math.max(0, maxChars));
  }
  return clean.slice(0, maxChars - 1) + '\u2026';
}

function formatCompactSpeed(bytesPerSec: number): string {
  if (!Number.isFinite(bytesPerSec) || bytesPerSec <= 0) {
    return '';
  }
  if (bytesPerSec >= 1024 * 1024) {
    return (bytesPerSec / (1024 * 1024)).toFixed(1) + ' MB/s';
  }
  return String(Math.max(1, Math.round(bytesPerSec / 1024))) + ' KB/s';
}

/**
 * 构建 HarmonyOS DATA_TRANSFER 系统实况窗（downloadTemplate）通知载荷：
 * - 所有字段长度严控在 202 字节上限内，零 Emoji；
 * - 多 P 批量缓存自动展示当前序位（如 2/5），封装阶段展示「正在封装 MP4」。
 */
export function buildOfflineDownloadLiveViewPayload(
  input: OfflineDownloadNotificationInput
): OfflineDownloadNotificationPayload {
  const done: number = Number.isFinite(input.completedCount) && input.completedCount > 0
    ? Math.floor(input.completedCount)
    : 0;
  const remain: number = Number.isFinite(input.remainingCount) && input.remainingCount > 0
    ? Math.floor(input.remainingCount)
    : 0;
  const totalItems: number = done + 1 + remain;
  const currentIdx: number = done + 1;
  const progressValue: number = computeOverallOfflineDownloadProgress({
    currentProgress: input.currentProgress,
    completedCount: done,
    remainingCount: remain,
    stage: input.stage
  });

  const baseAction: string = input.stage === 'exporting' ? '正在导出视频' : '正在离线缓存';
  const titleText: string = totalItems > 1
    ? (baseAction + ' (' + String(currentIdx) + '/' + String(totalItems) + ')')
    : baseAction;

  const shortItem: string = clampTextLength(
    input.itemTitle !== '' ? input.itemTitle : '离线缓存视频',
    26
  );
  const speedText: string = input.stage === 'downloading' ? formatCompactSpeed(input.speedBytesPerSec) : '';
  let statusSuffix: string = '';
  if (input.stage === 'muxing') {
    statusSuffix = '正在封装 MP4';
  } else if (input.stage === 'queued') {
    statusSuffix = '准备下载';
  } else if (speedText !== '') {
    statusSuffix = speedText;
  } else if (input.qualityLabel !== '') {
    statusSuffix = input.qualityLabel;
  } else {
    statusSuffix = String(progressValue) + '%';
  }

  const fileNameText: string = clampTextLength(shortItem + ' · ' + statusSuffix, 44);
  const liveViewText: string = clampTextLength(
    String(progressValue) + '% · ' + fileNameText,
    56
  );

  return {
    templateTitle: titleText,
    templateFileName: fileNameText,
    progressValue: progressValue,
    liveViewTitle: titleText,
    liveViewText: liveViewText
  };
}

/**
 * 实况窗进度通知发送节流与心跳门控：
 * - 首次必发、阶段或标题切换必发、force 必发；
 * - 进度变化 >= 1% 且距上次 >= 900ms 发送；
 * - 即使在极弱网或长视频封装阶段进度停滞，每 45s 强制发送一次心跳刷新，杜绝触发系统 10 分钟无更新撤单。
 */
export function shouldPublishDownloadProgressUpdate(input: DownloadNotificationThrottleInput): boolean {
  if (input.force || !input.hasPublishedOnce) {
    return true;
  }
  if (input.nextStage !== input.lastStage || input.nextTitle !== input.lastTitle) {
    return true;
  }
  const elapsed: number = input.nowMs - input.lastPublishMs;
  if (elapsed < 0 || elapsed >= OFFLINE_BG_PROGRESS_HEARTBEAT_MS) {
    return true;
  }
  if (input.nextProgress !== input.lastProgress && elapsed >= OFFLINE_BG_PROGRESS_MIN_INTERVAL_MS) {
    return true;
  }
  return false;
}

/**
 * 控制离线队列进度写入 AppStorage（offlineQueueTick）的退后台静默策略：
 * - 应用退后台期间屏蔽非强制高频 UI 广播，避免离屏窗口脏树堆积；切回前台由 EntryAbility 统一补刷一次。
 */
export function shouldSuppressOfflineUiTick(
  appInBackground: boolean,
  force: boolean,
  nowMs: number,
  lastTickMs: number,
  minIntervalMs: number = OFFLINE_UI_TICK_MIN_INTERVAL_MS
): boolean {
  if (appInBackground && !force) {
    return true;
  }
  if (force || lastTickMs <= 0 || minIntervalMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - lastTickMs;
  return elapsed >= 0 && elapsed < minIntervalMs;
}
