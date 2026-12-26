/**
 * 画中画 / 小窗弹幕开关、后台时钟同步、紧凑排版与后台帧驱动兜底纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 打通 `AppSettings.pipHideDanmaku`（「画中画小窗不加载弹幕」）的真实消费闭环：
 *    默认开启（true）保持小窗无弹幕的既有体验；用户关闭（false）且弹幕总开关开启时，
 *    系统画中画（PiPWindow customUIController）与应用内悬浮小窗（InAppPipOverlay）同步渲染弹幕；
 * 2. 精确界定后台 `onTimeUpdate` 何时继续同步弹幕时钟与 6 分钟弹幕分片：
 *    仅在系统画中画处于活跃/过渡态且允许小窗弹幕时放行，普通后台纯听视频仍零开销跳过；
 * 3. 为小尺寸画中画窗口（常见 180~320vp x 105~185vp）提供平滑缩放字号、顶部边距钳制与同屏密度收束；
 * 4. 在后台系统画中画场景下，若部分系统版本冻结主 Ability 的 DisplaySync VSync 回调，
 *    由纯规则判定何时无缝启用定时器兜底驱动，收到真实 VSync 帧后自动退回原生 DisplaySync。
 */

export interface PipDanmakuPolicyInput {
  danmakuOn: boolean;
  pipHideDanmaku: boolean;
  audioOnlyMode: boolean;
  isLive?: boolean;
  dataSaverHold?: boolean;
}

export interface BackgroundDanmakuSyncInput {
  systemPipLive: boolean;
  danmakuOn: boolean;
  pipHideDanmaku: boolean;
  audioOnlyMode: boolean;
  isLive?: boolean;
  dataSaverHold?: boolean;
}

export interface PipDanmakuDensitySpec {
  maxActive: number;
  gapPx: number;
}

/**
 * 判定当前小窗（系统画中画 / 应用内悬浮小窗）是否应加载并渲染弹幕：
 * - 遵守 `pipHideDanmaku`（true 时一律不加载/不渲染）；
 * - 同时遵守播放器弹幕总开关 `danmakuOn`，纯音频与省流拦截态不加载弹幕。
 */
export function shouldEnablePipDanmaku(input: PipDanmakuPolicyInput): boolean {
  if (!input.danmakuOn || input.pipHideDanmaku || input.audioOnlyMode || input.dataSaverHold === true) {
    return false;
  }
  return true;
}

/**
 * 判定应用处于后台（onBackground）时，`onTimeUpdate` 是否需要继续向弹幕桥同步进度并按需拉取后续 6 分钟弹幕分片：
 * - 仅在系统画中画存活且允许小窗弹幕的点播/番剧场景返回 true；
 * - 后台听视频、后台纯播放或 `pipHideDanmaku === true` 时保持返回 false，零额外开销。
 */
export function shouldSyncDanmakuClockInBackground(input: BackgroundDanmakuSyncInput): boolean {
  if (!input.systemPipLive || input.isLive === true) {
    return false;
  }
  return shouldEnablePipDanmaku({
    danmakuOn: input.danmakuOn,
    pipHideDanmaku: input.pipHideDanmaku,
    audioOnlyMode: input.audioOnlyMode,
    isLive: input.isLive,
    dataSaverHold: input.dataSaverHold
  });
}

/**
 * 判定系统画中画自定义弹幕叠加层当前是否应处于激活渲染态：
 * - 画中画被拖入屏幕侧边栏隐藏（activeStatusChange = false）时自动暂停，拉出后立即恢复。
 */
export function shouldRunSystemPipDanmakuOverlay(dmEnabled: boolean, pipVisible: boolean): boolean {
  return dmEnabled && pipVisible;
}

/**
 * 判定已创建的待机 PiPController 是否因 customUIController 配置变化（例如用户在设置中切换了
 * 「画中画小窗不加载弹幕」或在播放页切换了弹幕开关）而需要解绑并重建：
 * - 仅当绑定状态发生差异时返回 true，避免无变化时反复重建触发 WMS DetachAutoStartController。
 */
export function shouldRebindPipControllerForCustomUi(
  currentHasCustomUi: boolean,
  wantCustomUi: boolean
): boolean {
  return currentHasCustomUi !== wantCustomUi;
}

/**
 * 计算小窗 / 画中画场景下的紧凑基准字号（vp）：
 * - 在 ~105~185vp 高度的典型系统画中画与应用内小窗上，将字号收束到 9~12vp 舒适区间，
 *   让 3~5 行弹幕清晰可读而不遮满整个小画面；双击放大至大号画中画后平滑过渡至常规小窗字号。
 */
export function computePipDanmakuBaseFont(
  canvasW: number,
  canvasH: number,
  fontScale: number,
  adaptiveSize: boolean
): number {
  const clampedScale: number = Math.max(0.5, Math.min(1.6, Number.isFinite(fontScale) ? fontScale : 0.9));
  let refBase: number = 10;
  if (adaptiveSize) {
    if (canvasH > 0 && canvasH < 130) {
      refBase = 8.5;
    } else if (canvasH > 0 && canvasH < 180) {
      refBase = 9.2;
    } else if (canvasH > 0 && canvasH < 240) {
      refBase = 9.8;
    } else if (canvasW >= 420 && canvasH >= 240) {
      refBase = 11.5;
    } else {
      refBase = 10.5;
    }
  }
  return Math.max(8, Math.min(17, Math.round(refBase * clampedScale)));
}

/** 画中画窗口内无系统状态栏/挖孔，顶部边距钳制至紧凑区间 [0, 6] vp，避免浪费有限垂直轨道 */
export function resolvePipDanmakuTopMargin(topMargin: number): number {
  const safe: number = Number.isFinite(topMargin) ? Math.round(topMargin) : 2;
  return Math.max(0, Math.min(6, safe));
}

/** 收束小窗同屏弹幕上限与行内间距，避免窄画面出现大片空档或过度拥挤 */
export function resolvePipDanmakuDensityCap(
  densityMode: string,
  baseMaxActive: number,
  baseGapPx: number
): PipDanmakuDensitySpec {
  const safeMax: number = Math.max(8, Math.floor(Number.isFinite(baseMaxActive) ? baseMaxActive : 36));
  const safeGap: number = Math.max(8, Math.floor(Number.isFinite(baseGapPx) ? baseGapPx : 32));
  if (densityMode === 'unlimited') {
    return {
      maxActive: Math.min(safeMax, 48),
      gapPx: Math.max(10, Math.round(safeGap * 0.75))
    };
  }
  if (densityMode === 'dense') {
    return {
      maxActive: Math.min(safeMax, 32),
      gapPx: Math.max(12, Math.round(safeGap * 0.72))
    };
  }
  if (densityMode === 'sparse') {
    return {
      maxActive: Math.min(safeMax, 12),
      gapPx: Math.max(20, Math.round(safeGap * 0.72))
    };
  }
  return {
    maxActive: Math.min(safeMax, 22),
    gapPx: Math.max(14, Math.round(safeGap * 0.7))
  };
}

/**
 * 判定允许后台运行的画中画弹幕层在 DisplaySync 0 帧沉默时是否应启用轻量定时器兜底驱动：
 * - 普通前台弹幕层（allowInBackground = false）永不启用定时器兜底；
 * - 允许后台运行的画中画弹幕层，若看门狗首次重启后仍为 0 帧（典型：主窗口进后台后系统节流 VSync），
 *   即刻切入定时器驱动保证 50~60fps 平滑滚动。
 */
export function shouldStartDanmakuBgFallbackTimer(
  allowInBackground: boolean,
  wantRun: boolean,
  syncRunning: boolean,
  framesSinceStart: number,
  restartAttempts: number
): boolean {
  if (!allowInBackground || !wantRun || !syncRunning || framesSinceStart > 0) {
    return false;
  }
  return restartAttempts >= 1;
}
