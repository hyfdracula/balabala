import { ActiveContinuePayload } from './Types';

/**
 * 鸿蒙原生分布式应用接续（Continuation）生命周期与参数解析纯逻辑（零 SDK 依赖，支持 Node 单测）：
 *
 * 根因背景（#640）：
 * - 鸿蒙 Stage 模型下，接收端通过应用接续启动（LaunchReason.CONTINUATION）时，无论冷启动还是热启动，
 *   系统在 onCreate() / onNewWant() 后都会回调 onWindowStageRestore(windowStage)，而不会执行 onWindowStageCreate()。
 * - 同时，全站采用单页 Navigation（NavPathStack）挂载于 pages/Index，而非多页 Router；
 *   因此源端需显式设置 SUPPORT_CONTINUE_PAGE_STACK_KEY = false，目标端在冷启动时调用 restoreWindowStage
 *   并在 onWindowStageRestore 中完成窗口初始化与 loadContent('pages/Index')；热启动已加载主页面时则仅刷新窗口绑定，
 *   严禁重复 loadContent 销毁运行中的 UIContent 或吞掉 incomingLinkReq。
 * - 同时提供 PlayerPage / StoryPage 共用的源端接续快照构造器，确保竖屏连刷与普通播放页均可无缝向对端流转。
 */

/** 对齐 AbilityConstant.LaunchReason.CONTINUATION */
export const LAUNCH_REASON_CONTINUATION: number = 3;
/** 对齐 AbilityConstant.LaunchReason.APP_RECOVERY */
export const LAUNCH_REASON_APP_RECOVERY: number = 4;
/** 对齐 AbilityConstant.LaunchReason.PREPARE_CONTINUATION */
export const LAUNCH_REASON_PREPARE_CONTINUATION: number = 10;

/** 对齐 wantConstant.Params.SUPPORT_CONTINUE_PAGE_STACK_KEY */
export const SUPPORT_CONTINUE_PAGE_STACK_KEY: string = 'ohos.extra.param.key.supportContinuePageStack';
/** OpenHarmony/HarmonyOS 跨端接续携带的 Router 页面栈参数键 */
export const PAGE_STACK_PARAM_KEY: string = 'pageStack';

export const CONTINUE_PARAM_BVID: string = 'balabala_continue_bvid';
export const CONTINUE_PARAM_CID: string = 'balabala_continue_cid';
export const CONTINUE_PARAM_MS: string = 'balabala_continue_ms';
export const CONTINUE_PARAM_TITLE: string = 'balabala_continue_title';
export const CONTINUE_PARAM_COVER: string = 'balabala_continue_cover';
export const CONTINUE_PARAM_OWNER: string = 'balabala_continue_owner';

export interface ContinuationPlayParams {
  bvid: string;
  cid: number;
  startMs: number;
}

export interface ContinuationLaunchPlan {
  isContinuation: boolean;
  shouldSyncMissionContinueState: boolean;
  shouldApplyThemeEarly: boolean;
  shouldCallRestoreWindowStage: boolean;
  expectSystemPageStackRestore: boolean;
}

export type WindowStageRestoreAction = 'load_content' | 'bind_existing_chrome' | 'skip_in_flight';

export function isContinuationLaunchReason(launchReason: number): boolean {
  return launchReason === LAUNCH_REASON_CONTINUATION;
}

export function isWindowRestoreLaunchReason(launchReason: number): boolean {
  return launchReason === LAUNCH_REASON_CONTINUATION || launchReason === LAUNCH_REASON_APP_RECOVERY;
}

/**
 * 解析源端是否允许系统自动恢复 Router 页面栈（未显式传 false 时鸿蒙运行时默认为 true）。
 */
export function parseSupportContinuePageStack(params: Record<string, Object> | undefined): boolean {
  if (params === undefined) {
    return true;
  }
  return params[SUPPORT_CONTINUE_PAGE_STACK_KEY] !== false;
}

export function hasNonEmptyRouterPageStack(params: Record<string, Object> | undefined): boolean {
  if (params === undefined) {
    return false;
  }
  const raw: Object | undefined = params[PAGE_STACK_PARAM_KEY];
  return typeof raw === 'string' && raw.trim() !== '';
}

/**
 * 统一构造普通播放页（PlayerPage）与竖屏连刷页（StoryPage）写入 AppStorage('activeContinuePlay') 的跨端接续快照：
 * 清洗 bvid / 数值边界，非法或空 bvid 时返回 undefined，避免污染源端接续态。
 */
export function buildActiveContinuePayload(
  bvid: string,
  aid: number,
  cid: number,
  progressMs: number,
  title: string,
  cover: string,
  ownerName: string,
  ownerMid: number,
  ownerFace: string,
  durationSec: number
): ActiveContinuePayload | undefined {
  const cleanBvid: string = bvid.trim();
  if (cleanBvid === '') {
    return undefined;
  }
  return {
    bvid: cleanBvid,
    aid: Number.isFinite(aid) && aid > 0 ? Math.floor(aid) : 0,
    cid: Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0,
    title: title,
    cover: cover,
    ownerName: ownerName,
    ownerMid: Number.isFinite(ownerMid) && ownerMid > 0 ? Math.floor(ownerMid) : 0,
    ownerFace: ownerFace,
    duration: Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0,
    progressMs: Number.isFinite(progressMs) && progressMs > 0 ? Math.floor(progressMs) : 0
  };
}

/**
 * 源端 onContinue 写入接续播放参数与页面栈迁移策略：
 * 显式关闭系统默认 Router 页面栈恢复，保持与旧版键名完全兼容。
 */
export function populateContinueWantParams(
  wantParam: Record<string, Object>,
  bvid: string,
  cid: number,
  progressMs: number,
  title: string,
  cover: string,
  ownerName: string
): boolean {
  const cleanBvid: string = bvid.trim();
  if (cleanBvid === '') {
    return false;
  }
  wantParam[SUPPORT_CONTINUE_PAGE_STACK_KEY] = false;
  wantParam[CONTINUE_PARAM_BVID] = cleanBvid;
  wantParam[CONTINUE_PARAM_CID] = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
  wantParam[CONTINUE_PARAM_MS] = Number.isFinite(progressMs) && progressMs > 0 ? Math.floor(progressMs) : 0;
  wantParam[CONTINUE_PARAM_TITLE] = title;
  wantParam[CONTINUE_PARAM_COVER] = cover;
  wantParam[CONTINUE_PARAM_OWNER] = ownerName;
  return true;
}

/**
 * 目标端从 want.parameters 解析接续播放的 bvid / cid / 起始进度（毫秒）。
 */
export function extractContinuationPlayParams(
  params: Record<string, Object> | undefined
): ContinuationPlayParams | null {
  if (params === undefined) {
    return null;
  }
  const rawBvid: Object | undefined = params[CONTINUE_PARAM_BVID];
  if (typeof rawBvid !== 'string') {
    return null;
  }
  const bvid: string = rawBvid.trim();
  if (bvid === '') {
    return null;
  }
  const rawCid: number = Number(params[CONTINUE_PARAM_CID] ?? 0);
  const rawMs: number = Number(params[CONTINUE_PARAM_MS] ?? 0);
  return {
    bvid: bvid,
    cid: Number.isFinite(rawCid) && rawCid > 0 ? Math.floor(rawCid) : 0,
    startMs: Number.isFinite(rawMs) && rawMs > 0 ? Math.floor(rawMs) : 0
  };
}

/**
 * 决策目标端 onCreate / onNewWant 收到启动请求时的接续恢复计划：
 * - 冷启动或尚未加载主界面（含 WindowStage 销毁后残留无界面实例）时：提前同步主题并同步调用 restoreWindowStage；
 * - 热启动且主界面已加载时：仅同步接续状态，不调用 restoreWindowStage，避免破坏已挂载的 pages/Index 与 Navigation 栈；
 * - 兼容旧版源端（未传 SUPPORT_CONTINUE_PAGE_STACK_KEY=false 且携带非空 pageStack）时，标记 expectSystemPageStackRestore。
 */
export function resolveContinuationLaunchPlan(
  launchReason: number,
  isColdStart: boolean,
  mainContentLoaded: boolean,
  params: Record<string, Object> | undefined
): ContinuationLaunchPlan {
  if (!isContinuationLaunchReason(launchReason)) {
    return {
      isContinuation: false,
      shouldSyncMissionContinueState: false,
      shouldApplyThemeEarly: false,
      shouldCallRestoreWindowStage: false,
      expectSystemPageStackRestore: false
    };
  }
  const needColdWindowRestore: boolean = isColdStart || !mainContentLoaded;
  const supportPageStack: boolean = parseSupportContinuePageStack(params);
  const hasPageStack: boolean = hasNonEmptyRouterPageStack(params);
  return {
    isContinuation: true,
    shouldSyncMissionContinueState: true,
    shouldApplyThemeEarly: needColdWindowRestore,
    shouldCallRestoreWindowStage: needColdWindowRestore,
    expectSystemPageStackRestore: needColdWindowRestore && supportPageStack && hasPageStack
  };
}

/**
 * 决策目标端 onWindowStageRestore(windowStage) 的主窗口加载策略：
 * - 已有 loadContent 正在进行中：不重复发起，仅保持最新事件绑定；
 * - 主页面已加载（热启动接续）：仅刷新窗口绑定与事件监听，不重复 loadContent（防重建销毁页面并吞掉 incomingLinkReq）；
 * - 兼容旧版源端冷启动且系统已通过 RestorePageStack 恢复有效页面栈：补齐窗口全屏/状态栏/安全区/适配绑定，不重复 loadContent；
 * - 其余冷启动接续（含新版 SUPPORT_CONTINUE_PAGE_STACK_KEY=false 及 pageStack 缺省兜底）：走完整窗口初始化并 loadContent('pages/Index')。
 */
export function resolveWindowStageRestoreAction(
  mainContentLoaded: boolean,
  windowLoadInFlight: boolean,
  expectSystemPageStackRestore: boolean,
  windowHasLoadedPage: boolean
): WindowStageRestoreAction {
  if (windowLoadInFlight) {
    return 'skip_in_flight';
  }
  if (mainContentLoaded) {
    return 'bind_existing_chrome';
  }
  if (expectSystemPageStackRestore && windowHasLoadedPage) {
    return 'bind_existing_chrome';
  }
  return 'load_content';
}
