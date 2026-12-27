/**
 * 竖屏视频（Story）评论区与楼中楼动效纯逻辑模块（零鸿蒙 SDK 依赖，支持 Node 秒级单测）：
 * - 计算评论区打开/铺满/收起时竖屏视频舞台的协同缩放与位移姿态（适配 9:16 竖屏、16:9 横屏、方屏/阔屏、平板与 VR）；
 * - 计算楼中楼二级层与主评论底层的视差位移、缩放与透明度曲线，确保沉浸玻璃态下零透字重影且保留滚动位；
 * - 管理评论抽屉退场尾迹锁态、代次防串台与连点重开队列。
 */

export const STORY_COMMENT_HALF_RATIO: number = 0.74;
export const STORY_COMMENT_DETENT_HALF: string = '74%';
export const STORY_COMMENT_TOP_PREVIEW_MIN_H_VP: number = 84;
/** 对齐 HarmonyOS API 26 bindSheet 弹簧退场实测拖尾（650~1050ms），避免 750ms 兜底提前清锁引发新旧代次碰撞 */
export const STORY_COMMENT_SHEET_DISMISS_FALLBACK_MS: number = 1400;

export type StoryCommentStageMode = 'idle' | 'top_preview' | 'recessed';

export interface StoryCommentStageInput {
  commentOpen: boolean;
  expandedFull: boolean;
  stageW: number;
  stageH: number;
  topInset: number;
  renderW: number;
  renderH: number;
  baseShiftUp: number;
  isSquareOrWide: boolean;
  isVrActive: boolean;
  isFlagshipMotion: boolean;
}

export interface StoryCommentStagePose {
  scale: number;
  translateY: number;
  chromeOpacity: number;
  mode: StoryCommentStageMode;
}

export interface StorySubReplyLayerStyle {
  mainTranslateX: number;
  mainScale: number;
  mainOpacity: number;
  subTranslateX: number;
  subOpacity: number;
  showDividerRim: boolean;
}

function clampNum(v: number, lo: number, hi: number): number {
  if (!Number.isFinite(v)) {
    return lo;
  }
  if (v < lo) {
    return lo;
  }
  if (v > hi) {
    return hi;
  }
  return v;
}

/**
 * 计算竖屏视频舞台在评论区不同开合/铺满状态下的协同姿态：
 * - 关闭态：完整恢复 1.0x 原位与悬浮控件显示；
 * - 手机竖屏半开态（74%）：平滑缩小并上移至评论抽屉上方的可视窗口（状态栏下方 4vp 至抽屉上沿上方 6vp），
 *   边看评论边完整观看视频画面；
 * - 铺满态 / 折叠方屏 / 平板宽屏 / 极矮屏 / VR 全景：采用轻度景深微缩，不把画面压成极细条。
 */
export function storyComputeCommentStagePose(input: StoryCommentStageInput): StoryCommentStagePose {
  if (!input.commentOpen) {
    return {
      scale: 1,
      translateY: 0,
      chromeOpacity: 1,
      mode: 'idle'
    };
  }
  const stageW: number = (Number.isFinite(input.stageW) && input.stageW > 100) ? input.stageW : 390;
  const stageH: number = (Number.isFinite(input.stageH) && input.stageH > 100) ? input.stageH : 844;
  const topInset: number = clampNum(input.topInset, 0, stageH * 0.25);

  if (!input.expandedFull && !input.isSquareOrWide && !input.isVrActive) {
    const sheetTopY: number = stageH * (1 - STORY_COMMENT_HALF_RATIO);
    const availTop: number = topInset + 4;
    const availBottom: number = sheetTopY - 6;
    const availH: number = availBottom - availTop;
    if (availH >= STORY_COMMENT_TOP_PREVIEW_MIN_H_VP) {
      const effRenderH: number = (Number.isFinite(input.renderH) && input.renderH > 60) ? input.renderH : stageH;
      const effRenderW: number = (Number.isFinite(input.renderW) && input.renderW > 60) ? input.renderW : stageW;
      const scaleByH: number = availH / effRenderH;
      const scaleByW: number = Math.max(120, stageW - 24) / effRenderW;
      const rawScale: number = clampNum(Math.min(scaleByH, scaleByW), 0.20, 0.92);
      const scale: number = Math.round(rawScale * 1000) / 1000;
      const baseShift: number = (Number.isFinite(input.baseShiftUp) && input.baseShiftUp > 0) ? input.baseShiftUp : 0;
      const targetCenterY: number = (availTop + availBottom) * 0.5;
      const scaledCenterY: number = stageH * 0.5 - baseShift * scale;
      const translateY: number = Math.round((targetCenterY - scaledCenterY) * 10) / 10;
      return {
        scale: scale,
        translateY: translateY,
        chromeOpacity: 0,
        mode: 'top_preview'
      };
    }
  }

  return {
    scale: input.isFlagshipMotion ? 0.94 : 0.97,
    translateY: 0,
    chromeOpacity: 0,
    mode: 'recessed'
  };
}

/**
 * 计算楼中楼二级层与主评论底层在进度 progress (0 -> 1) 下的协同变换：
 * - 主评论层向左视差退让、微缩并快速淡出（progress >= 0.42 即达 0 透明度，彻底杜绝半透液态玻璃下双层文字透底与交叉重影）；
 * - 楼中楼层自右侧平滑推入/滑出并同步渐显，过渡中途呈现 0.5vp 边缘高光分隔线，落位后无缝融合。
 */
export function storyComputeSubReplyLayerStyle(
  progress: number,
  sheetWidthVp: number,
  isFlagshipMotion: boolean
): StorySubReplyLayerStyle {
  const p: number = clampNum(progress, 0, 1);
  const w: number = (Number.isFinite(sheetWidthVp) && sheetWidthVp > 120) ? sheetWidthVp : 390;
  const mainShiftMax: number = isFlagshipMotion ? 40 : 20;
  const mainScaleDrop: number = isFlagshipMotion ? 0.035 : 0.015;
  const rawMainTx: number = Math.round((-mainShiftMax * p) * 10) / 10;
  const mainTranslateX: number = rawMainTx === 0 ? 0 : rawMainTx;
  const mainScale: number = Math.round((1 - mainScaleDrop * p) * 10000) / 10000;
  const mainOpacity: number = Math.round(clampNum(1 - p * 2.4, 0, 1) * 1000) / 1000;
  const rawSubTx: number = Math.round(((1 - p) * w) * 10) / 10;
  const subTranslateX: number = rawSubTx === 0 ? 0 : rawSubTx;
  const subOpacity: number = Math.round(clampNum(p * 2.2, 0, 1) * 1000) / 1000;
  const showDividerRim: boolean = p > 0.01 && p < 0.99;
  return {
    mainTranslateX: mainTranslateX,
    mainScale: mainScale,
    mainOpacity: mainOpacity,
    subTranslateX: subTranslateX,
    subOpacity: subOpacity,
    showDividerRim: showDividerRim
  };
}

/** 评论抽屉内容首帧承接位移（与全局动效档位联动，避免白屏或生硬硬绘） */
export function storySheetBodyStartOffsetVp(isFlagshipMotion: boolean): number {
  return isFlagshipMotion ? 14 : 7;
}

/** 评论抽屉内容首帧承接透明度（首帧即保持高可见度，绝不闪白或黑屏） */
export function storySheetBodyStartOpacity(isFlagshipMotion: boolean): number {
  return isFlagshipMotion ? 0.88 : 0.94;
}

/**
 * 评论抽屉宿主退场锁态与连点重开队列控制器（零 SDK 依赖，可单测）：
 * - 规避鸿蒙 bindSheet 弹簧退场拖尾期间再次点击评论按钮被吞掉或触发半模态闪屏；
 * - 统一管理 sessionGen 代次、1400ms 退场兜底定时与 24ms 重开防抖定时，防止离页残留。
 */
export class StoryCommentSheetHostState {
  dismissing: boolean = false;
  sessionGen: number = 0;
  pendingReopen: boolean = false;
  private dismissFallbackTimer: number = -1;
  private reopenTimer: number = -1;
  private chromeRestoreTimer: number = -1;
  private stageSettleTimer: number = -1;

  clearStageTimers(): void {
    if (this.chromeRestoreTimer >= 0) {
      clearTimeout(this.chromeRestoreTimer);
      this.chromeRestoreTimer = -1;
    }
    if (this.stageSettleTimer >= 0) {
      clearTimeout(this.stageSettleTimer);
      this.stageSettleTimer = -1;
    }
  }

  scheduleChromeRestore(delayMs: number, fn: () => void): void {
    if (this.chromeRestoreTimer >= 0) {
      clearTimeout(this.chromeRestoreTimer);
    }
    this.chromeRestoreTimer = setTimeout(() => {
      this.chromeRestoreTimer = -1;
      fn();
    }, Math.max(0, delayMs));
  }

  scheduleStageSettle(delayMs: number, fn: () => void): void {
    if (this.stageSettleTimer >= 0) {
      clearTimeout(this.stageSettleTimer);
    }
    this.stageSettleTimer = setTimeout(() => {
      this.stageSettleTimer = -1;
      fn();
    }, Math.max(0, delayMs));
  }

  clearTimers(): void {
    if (this.dismissFallbackTimer >= 0) {
      clearTimeout(this.dismissFallbackTimer);
      this.dismissFallbackTimer = -1;
    }
    if (this.reopenTimer >= 0) {
      clearTimeout(this.reopenTimer);
      this.reopenTimer = -1;
    }
  }

  dispose(): void {
    this.clearTimers();
    this.clearStageTimers();
    this.pendingReopen = false;
    this.dismissing = false;
  }

  /** 请求打开评论抽屉：若正在退场拖尾则排队等待，否则递增代次允许打开。 */
  requestOpen(currentlyOpen: boolean): boolean {
    if (this.dismissing) {
      this.pendingReopen = true;
      return false;
    }
    this.pendingReopen = false;
    this.clearTimers();
    if (!currentlyOpen) {
      this.sessionGen += 1;
    }
    return true;
  }

  /** 进入退场锁态：返回 true 表示首次进入退场（宿主应立刻启动舞台复位动效）。 */
  beginDismiss(
    isDisposed: () => boolean,
    onFallbackFinalize: () => void,
    fallbackMs: number = STORY_COMMENT_SHEET_DISMISS_FALLBACK_MS
  ): boolean {
    const firstDismiss: boolean = !this.dismissing;
    this.dismissing = true;
    if (this.dismissFallbackTimer >= 0) {
      clearTimeout(this.dismissFallbackTimer);
      this.dismissFallbackTimer = -1;
    }
    const expectedGen: number = this.sessionGen;
    this.dismissFallbackTimer = setTimeout(() => {
      this.dismissFallbackTimer = -1;
      if (isDisposed() || expectedGen !== this.sessionGen || !this.dismissing) {
        return;
      }
      this.dismissing = false;
      onFallbackFinalize();
    }, fallbackMs);
    return firstDismiss;
  }

  /** 主动关闭评论抽屉：清空待重开队列，若当前处于打开态则进入退场锁态。 */
  requestClose(
    currentlyOpen: boolean,
    isDisposed: () => boolean,
    onFallbackFinalize: () => void
  ): boolean {
    this.pendingReopen = false;
    if (this.reopenTimer >= 0) {
      clearTimeout(this.reopenTimer);
      this.reopenTimer = -1;
    }
    if (currentlyOpen) {
      this.beginDismiss(isDisposed, onFallbackFinalize);
      return true;
    }
    return false;
  }

  /** 半模态 onDisappear 回调收口：按代次防串台，释放退场锁态并按需触发排队重开。 */
  handleDisappear(
    capturedGen: number,
    canReopenNow: () => boolean,
    onReopen: () => void,
    reopenDelayMs: number = 24
  ): boolean {
    if (capturedGen !== this.sessionGen) {
      return false;
    }
    if (this.dismissFallbackTimer >= 0) {
      clearTimeout(this.dismissFallbackTimer);
      this.dismissFallbackTimer = -1;
    }
    this.dismissing = false;
    if (this.pendingReopen) {
      this.pendingReopen = false;
      if (canReopenNow()) {
        if (this.reopenTimer >= 0) {
          clearTimeout(this.reopenTimer);
        }
        this.reopenTimer = setTimeout(() => {
          this.reopenTimer = -1;
          if (!this.dismissing && canReopenNow()) {
            onReopen();
          }
        }, reopenDelayMs);
      }
    }
    return true;
  }
}

export interface StoryCommentDismissChoreography {
  stageDurationMs: number;
  chromeRestoreDelayMs: number;
  chromeRestoreDurationMs: number;
  stageSettleMs: number;
}

/**
 * 计算竖屏评论抽屉收起（侧滑返回 / 下滑关闭 / 点关闭钮）的两段式视觉编排：
 * - 第 0 帧仅以纯 GPU scale/translate 归位视频舞台，暂缓恢复 10+ 层半透玻璃 HUD 与弹幕叠加层，
 *   避免与实时液态玻璃半模态退场叠帧造成 Rosen 离屏合成瓶颈；
 * - 待半模态滑过中上部视口后（约 36% 时长）柔和淡入顶底控栏与字幕，并在 stageSettleMs 解除弹幕与进度暂停。
 */
export function storyResolveCommentDismissChoreography(
  closeDurationMs: number,
  isFlagshipMotion: boolean
): StoryCommentDismissChoreography {
  const safeDur: number = Number.isFinite(closeDurationMs) && closeDurationMs > 60
    ? Math.round(closeDurationMs)
    : (isFlagshipMotion ? 250 : 200);
  const chromeDelay: number = Math.max(36, Math.min(130, Math.round(safeDur * (isFlagshipMotion ? 0.36 : 0.32))));
  const chromeDur: number = Math.max(55, Math.round(safeDur * 0.56));
  const settleMs: number = Math.max(safeDur, chromeDelay + chromeDur) + 24;
  return {
    stageDurationMs: safeDur,
    chromeRestoreDelayMs: chromeDelay,
    chromeRestoreDurationMs: chromeDur,
    stageSettleMs: settleMs
  };
}

/**
 * 竖屏评论抽屉打开及开合过渡期间弹幕已完全透明不可见，暂停 60/120Hz DanmakuOverlay 绘制
 * 可避免后台 Canvas 持续触发液态玻璃重采样并在侧滑返回/键盘升降时抢占主线程。
 */
export function storyShouldPauseDanmakuForCommentSheet(
  commentSheetOpen: boolean,
  commentStageTransitioning: boolean
): boolean {
  return commentSheetOpen || commentStageTransitioning;
}

/**
 * 竖屏评论抽屉打开及开合过渡期间底部进度条不可见，暂停 10Hz @State currentMs 刷新，
 * 消除宿主 10000 行 StoryPage 在键盘升降与侧滑关闭期间的周期性脏检查重绘，收起落定后再一次补齐。
 */
export function storyShouldPauseTimeSyncForCommentSheet(
  commentSheetOpen: boolean,
  commentStageTransitioning: boolean
): boolean {
  return commentSheetOpen || commentStageTransitioning;
}

/**
 * 竖屏评论双页签（按热度 / 按时间）LazyForEach 虚拟列表动态 cachedCount：
 * - 当前可见页签保底预渲染 4 条兼顾顺滑滑动；
 * - 离屏保活页签收敛为 0，彻底消除键盘升降连续调高时双页签同步全量测量掉帧。
 */
export function storyResolveCommentPaneCachedCount(isActivePane: boolean): number {
  return isActivePane ? 4 : 0;
}

export type StoryCommentBackStep =
  'close_sub_emote' | 'close_sub_composer' | 'close_sub_dialog' | 'close_sub_panel' | 'close_main_emote' | 'dismiss_sheet';

/**
 * 裁定 Story 评论抽屉收到侧滑/系统返回手势时的分层退栈动作：
 * - 楼中楼表情栏 > 楼中楼弹出回复栏 > 楼中楼查看对话 > 楼中楼面板 > 主评论表情栏 > 关闭整个抽屉；
 * - 保证在弹出回复栏或「查看对话」内返回时逐层回退，不会一步退穿关闭整个评论抽屉。
 */
export function storyResolveCommentBackStep(
  subPanelOpen: boolean,
  subEmoteOpen: boolean,
  subDialogOpen: boolean,
  commentEmoteOpen: boolean,
  subComposerOpen: boolean = false
): StoryCommentBackStep {
  if (subPanelOpen) {
    if (subEmoteOpen) {
      return 'close_sub_emote';
    }
    if (subComposerOpen) {
      return 'close_sub_composer';
    }
    if (subDialogOpen) {
      return 'close_sub_dialog';
    }
    return 'close_sub_panel';
  }
  if (commentEmoteOpen) {
    return 'close_main_emote';
  }
  return 'dismiss_sheet';
}
