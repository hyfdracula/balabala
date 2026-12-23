/**
 * 全屏大图查看器生命周期安全与状态机纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）。
 *
 * 解决 #526 评论区图片偶发无法点开 / 点开后无法退出 / 单图关闭期 TypeError 污染根页渲染树问题，
 * 并统一纳管 #525 保存浮层的延迟收尾状态，杜绝 ModalTransition.NONE 同步 onDisappear 渲染期改态：
 * 1. 单图模式传参防 undefined 泄漏（this.bigImgUrls[0] 在数组清空瞬间可能求值为 undefined）；
 * 2. BigImageZoomPane 目标链接与 EXIF 探测入口空值硬防线，杜绝 needsProbe(undefined) 抛出 TypeError；
 * 3. bindContentCover onDisappear 零渲染期状态写入判定与意外消失自愈判定，消除 AceStateMgmt 渲染期改态错误；
 * 4. bindContentCover onWillDismiss 强制逃逸判定与单调打开序号去重 / 卡死自愈策略。
 */

export interface BigImageDisappearStateSnapshot {
  bigImgOpen: boolean;
  bigImg: string;
  bigImgClosing: boolean;
  bigImgUrlsLength: number;
  viewerImgUrl: string;
  bigImgHeroStage: boolean;
  bigImgContentVisible: boolean;
  bigImgDarkSurfaceActive: boolean;
  bigImgSaveMenuOpen?: boolean;
}

export type BigImageWillDismissAction = 'force_dismiss' | 'animate_close';

export type BigImageOpenMountAction = 'mount_fresh' | 'reuse_visible' | 'cycle_desynced';

/**
 * 规范化可能来自 ArkUI 卸载竞态的空值图片链接，始终返回非 undefined 字符串。
 */
export function normalizeBigImageUrl(rawUrl: string | undefined | null): string {
  if (rawUrl === undefined || rawUrl === null) {
    return '';
  }
  return rawUrl;
}

/**
 * 严格判定非空字符串图片链接（供 EXIF 探测与目标链接解析共用，防 undefined 触发 .toLowerCase() 崩溃）。
 */
export function isNonEmptyBigImageUrl(rawUrl: string | undefined | null): boolean {
  return rawUrl !== undefined && rawUrl !== null && rawUrl !== '';
}

/**
 * 从大图画廊数组安全读取单图首项链接；数组在关闭卸载瞬间被清空为 [] 时返回 '' 而非 undefined。
 */
export function resolveBigImageSingleThumbUrl(urls: string[] | undefined | null): string {
  if (urls === undefined || urls === null || urls.length === 0) {
    return '';
  }
  return normalizeBigImageUrl(urls[0]);
}

/**
 * 解析 BigImageZoomPane 当前降级档位下的目标加载链接：
 * - 任何空/undefined thumbUrl 立即返回 ''，严禁原样回吐 undefined；
 * - 保持 fallbackLevel 0（目标画质）-> 1（高清 hd）-> 2（缩略图）完整三级回退契约。
 */
export function resolveBigImagePaneTargetUrl(
  thumbUrl: string | undefined | null,
  quality: string | undefined | null,
  fallbackLevel: number,
  formatBigImgUrl: (raw: string, quality: string) => string
): string {
  const safeThumb: string = normalizeBigImageUrl(thumbUrl);
  if (safeThumb === '') {
    return '';
  }
  if (fallbackLevel >= 2) {
    return safeThumb;
  }
  if (fallbackLevel === 1) {
    const hd: string = normalizeBigImageUrl(formatBigImgUrl(safeThumb, 'hd'));
    return hd !== '' ? hd : safeThumb;
  }
  const safeQuality: string = (quality !== undefined && quality !== null && quality !== '') ? quality : 'orig';
  const target: string = normalizeBigImageUrl(formatBigImgUrl(safeThumb, safeQuality));
  return target !== '' ? target : safeThumb;
}

/**
 * 判定 bindContentCover.onDisappear 是否需要延迟补齐清理：
 * - 正常经 finalizeBigImgClosed 关闭时全部状态已清零，返回 false，避免在 ModalTransition.NONE 同步
 *   onDisappear（仍处于 Index.rerender 内部）重复写入 this.bigImgUrls = [] 等状态触发 AceStateMgmt 渲染期改态报错；
 * - 若模态层被系统/外部异常销毁且残留任意打开、保存浮层或关闭中状态（含 bigImg 非空），返回 true，交由下一宏任务安全收尾，
 *   防止 bigImg/bigImgOpen 残留导致后续点击「实际点开但跳不出来」或拦截返回键。
 */
export function shouldScheduleBigImageDisappearCleanup(
  state: BigImageDisappearStateSnapshot,
  appearSeq: number,
  currentAnimSeq: number
): boolean {
  if (appearSeq > 0 && currentAnimSeq > appearSeq) {
    // 属于已过期旧会话的延迟 onDisappear，严禁误伤刚重新打开的新会话
    return false;
  }
  return state.bigImgOpen ||
    state.bigImg !== '' ||
    state.bigImgClosing ||
    state.bigImgUrlsLength > 0 ||
    state.viewerImgUrl !== '' ||
    state.bigImgHeroStage ||
    state.bigImgContentVisible ||
    state.bigImgDarkSurfaceActive ||
    state.bigImgSaveMenuOpen === true;
}

/**
 * 判定 bindContentCover.onWillDismiss 应走平滑退场动画还是强制立刻 dismiss：
 * - 正在关闭中（二次侧滑/连按返回）、bigImgOpen 已为 false 脱节态、或 bigImg 已为空时必须立即 force_dismiss，
 *   杜绝模态层滞留屏幕无法退出。
 */
export function decideBigImageWillDismiss(
  bigImgOpen: boolean,
  bigImgClosing: boolean,
  bigImg: string
): BigImageWillDismissAction {
  if (bigImgClosing || !bigImgOpen || bigImg === '') {
    return 'force_dismiss';
  }
  return 'animate_close';
}

/**
 * 判定 onBigImgOpenTick 收到打开请求时是否需要执行 openBigImgViewer：
 * - 若该 tick 已由同一次调用链中的 onBigImgChange 处理过，则严格去重避免二次消费 pendingBigImg 丢失一镜到底；
 * - 其余情况只要 bigImg 非空，且处于未打开、关闭中、或模态层实际未挂载脱节态，必须触发打开/自愈。
 */
export function shouldHandleBigImageOpenTick(
  bigImg: string,
  tick: number,
  lastHandledTick: number,
  bigImgOpen: boolean,
  bigImgClosing: boolean,
  coverVisible: boolean,
  openPendingCover: boolean
): boolean {
  if (bigImg === '') {
    return false;
  }
  if (tick > 0 && tick === lastHandledTick) {
    return false;
  }
  if (!bigImgOpen || bigImgClosing) {
    return true;
  }
  return !coverVisible && !openPendingCover;
}

/**
 * 判定 openBigImgViewer 挂载 bindContentCover 的动作：
 * - bigImgOpen 为 false：正常 fresh 挂载；
 * - bigImgOpen 为 true 且 coverVisible 为 true：模态层已在屏上（如关闭动画中途重开），直接复用；
 * - bigImgOpen 为 true 但 coverVisible 为 false 且无待挂载：状态与真实模态层脱节，需先置 false 再拉起 true 触发边缘重建。
 */
export function resolveBigImageOpenMountAction(
  bigImgOpen: boolean,
  coverVisible: boolean,
  openPendingCover: boolean
): BigImageOpenMountAction {
  if (!bigImgOpen) {
    return 'mount_fresh';
  }
  if (coverVisible) {
    return 'reuse_visible';
  }
  return openPendingCover ? 'mount_fresh' : 'cycle_desynced';
}

/**
 * 计算严格单调递增的打开/关闭时间戳序号，避免同毫秒连续点击导致 @Watch 不触发。
 */
export function nextMonotonicBigImageTick(nowMs: number, prevTick: number, seqFallback: number): number {
  const safeNow: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : 0;
  const safePrev: number = Number.isFinite(prevTick) && prevTick > 0 ? Math.floor(prevTick) : 0;
  const safeSeq: number = Number.isFinite(seqFallback) && seqFallback > 0 ? Math.floor(seqFallback) : 1;
  return Math.max(safeNow, safePrev + 1, safeSeq);
}
