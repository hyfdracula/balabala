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

export interface HeroMeasuredRectVp {
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface HeroMeasuredRectInput {
  rawWidthVp: number;
  rawHeightVp: number;
  layoutLeftVp: number;
  layoutTopVp: number;
  transformLeftVp?: number;
  transformTopVp?: number;
  hasTransformPos?: boolean;
  scaleX: number;
  scaleY: number;
  translateXOffsetVp: number;
  translateYOffsetVp: number;
  ignoreScale: boolean;
  winW: number;
  winH: number;
}

/**
 * 统一结算组件相对窗口左上角的实际视觉矩形（单位：vp，零 SDK 依赖）：
 * - 鸿蒙 ArkUI 原生半模态 bindSheet（SheetPage）通过渲染层 translateY/translateX 定位抽屉，
 *   其布局坐标 windowOffset 恒从 (0, 0) 起算，导致仅读 getRectangleById().windowOffset 时，
 *   Story 评论区（及所有半模态/平移容器内的评论图片）展开与归位坐标向上/向左严重错位；
 * - 当 ignoreScale 为 false 且提供有效 FrameNode.getPositionToWindowWithTransform()（vp）时，
 *   直接采用含全部祖先与自身绘制变换的真实窗口视觉坐标，与根页 bindContentCover 坐标系精确对齐；
 * - 当 ignoreScale 为 true（卡片/底栏圆钮按压态 clickEffect 去抖）或运行环境未提供 FrameNode 变换坐标时，
 *   平滑回退至原有布局坐标 + 自身平移/缩放补偿公式，零回归影响既有卡片/搜索/Story 进退场转场。
 */
export function resolveHeroMeasuredRectVp(input: HeroMeasuredRectInput): HeroMeasuredRectVp | null {
  if (!Number.isFinite(input.rawWidthVp) || !Number.isFinite(input.rawHeightVp) ||
    input.rawWidthVp <= 0 || input.rawHeightVp <= 0) {
    return null;
  }
  const sx: number = (!input.ignoreScale && Number.isFinite(input.scaleX) && input.scaleX > 0.05)
    ? input.scaleX
    : 1.0;
  const sy: number = (!input.ignoreScale && Number.isFinite(input.scaleY) && input.scaleY > 0.05)
    ? input.scaleY
    : 1.0;
  const widthVp: number = input.rawWidthVp * sx;
  const heightVp: number = input.rawHeightVp * sy;

  const useTransformPos: boolean = !input.ignoreScale &&
    input.hasTransformPos === true &&
    input.transformLeftVp !== undefined &&
    input.transformTopVp !== undefined &&
    Number.isFinite(input.transformLeftVp) &&
    Number.isFinite(input.transformTopVp);

  let leftVp: number;
  let topVp: number;
  if (useTransformPos) {
    leftVp = input.transformLeftVp as number;
    topVp = input.transformTopVp as number;
  } else {
    const baseLeft: number = Number.isFinite(input.layoutLeftVp) ? input.layoutLeftVp : 0;
    const baseTop: number = Number.isFinite(input.layoutTopVp) ? input.layoutTopVp : 0;
    const txVp: number = Number.isFinite(input.translateXOffsetVp) ? input.translateXOffsetVp : 0;
    const tyVp: number = Number.isFinite(input.translateYOffsetVp) ? input.translateYOffsetVp : 0;
    const gapW: number = input.rawWidthVp * (1 - sx) * 0.5;
    const gapH: number = input.rawHeightVp * (1 - sy) * 0.5;
    leftVp = baseLeft + txVp + gapW;
    topVp = baseTop + tyVp + gapH;
  }

  if (!Number.isFinite(leftVp) || !Number.isFinite(topVp) ||
    !Number.isFinite(widthVp) || !Number.isFinite(heightVp)) {
    return null;
  }
  if (widthVp < 18 || heightVp < 18) {
    return null;
  }
  const winW: number = Number.isFinite(input.winW) && input.winW > 100 ? input.winW : 390;
  const winH: number = Number.isFinite(input.winH) && input.winH > 100 ? input.winH : 844;
  if (leftVp + widthVp <= 2 || leftVp >= winW - 2 || topVp + heightVp <= 2 || topVp >= winH - 2) {
    return null;
  }
  if (widthVp > winW + 24 || heightVp > winH + 24) {
    return null;
  }
  return {
    left: leftVp,
    top: topVp,
    width: widthVp,
    height: heightVp
  };
}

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

/** 底部贴角按钮高度（vp，兼顾触控舒适度与鸿蒙 SaveButton 安全控件最小边界要求） */
export const BIG_IMAGE_ACTION_BTN_HEIGHT_VP: number = 38;
/** 手机竖屏/紧凑窗贴角左右边距（vp） */
export const BIG_IMAGE_BASE_EDGE_PAD_COMPACT_VP: number = 16;
/** 折叠屏展开/平板/横屏宽窗贴角左右边距（vp） */
export const BIG_IMAGE_BASE_EDGE_PAD_WIDE_VP: number = 20;
/** 宽屏边距切换断点（vp） */
export const BIG_IMAGE_WIDE_BREAKPOINT_VP: number = 600;
/** 横屏侧边摄像头挖孔避让额外呼吸留白（vp） */
export const BIG_IMAGE_CUTOUT_EXTRA_GAP_VP: number = 12;
/** 单侧挖孔避让硬上限（vp），防异常上报把按钮推向画面中央 */
const BIG_IMAGE_CUTOUT_MAX_VP: number = 96;
/** 内联指示点与左右贴角按钮碰撞判定预留宽度（vp，为大字体预留余量） */
const BIG_IMAGE_QUALITY_BTN_RESERVE_VP: number = 98;
const BIG_IMAGE_SAVE_BTN_RESERVE_VP: number = 128;
const BIG_IMAGE_SHARE_BTN_RESERVE_VP: number = 84;
const BIG_IMAGE_DOTS_SAFE_GAP_VP: number = 24;

export interface BigImageCutoutSideInsets {
  leftInsetVp: number;
  rightInsetVp: number;
}

export interface BigImageChromeLayoutInput {
  winW: number;
  winH: number;
  bottomInset: number;
  cutoutBoundsRaw: string;
  imageCount: number;
  batchCount: number;
  canSwitchQuality: boolean;
  saving: boolean;
  loadingHd: boolean;
  saveMenuOpen: boolean;
  qualityMenuOpen: boolean;
  sharing?: boolean;
  hasShareBtn?: boolean;
}

export interface BigImageChromeLayout {
  leftPad: number;
  rightPad: number;
  bottomOffset: number;
  innerTopPad: number;
  innerBottomPad: number;
  actionBtnHeight: number;
  showDots: boolean;
  dotsInline: boolean;
  statusAlignRight: boolean;
  showBatchHint: boolean;
  bottomHostHeight: number;
  bottomChromeInset: number;
}

function parseSideCutoutToken(tok: string): number[] {
  const parts: string[] = tok.split(',');
  if (parts.length !== 4) {
    return [0, 0, 0, 0];
  }
  const l: number = Number(parts[0]);
  const t: number = Number(parts[1]);
  const w: number = Number(parts[2]);
  const h: number = Number(parts[3]);
  if (!Number.isFinite(l) || !Number.isFinite(t) || !Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
    return [0, 0, 0, 0];
  }
  return [Math.max(0, l), Math.max(0, t), w, h];
}

/**
 * 从 SafeArea.serializeCutoutSnapshot 的序列化字符串（winW,winH|top|right|left|bottom）
 * 中提取左右侧物理挖孔入侵深度（vp）。若快照方向与当前窗口方向不一致（旋转过渡态），返回 0 避免错位避让。
 */
export function extractBigImageCutoutSideInsets(
  cutoutRaw: string | undefined | null,
  curWinW: number,
  curWinH: number
): BigImageCutoutSideInsets {
  if (cutoutRaw === undefined || cutoutRaw === null || cutoutRaw === '') {
    return { leftInsetVp: 0, rightInsetVp: 0 };
  }
  const segs: string[] = cutoutRaw.split('|');
  if (segs.length !== 5) {
    return { leftInsetVp: 0, rightInsetVp: 0 };
  }
  const dims: string[] = segs[0].split(',');
  if (dims.length !== 2) {
    return { leftInsetVp: 0, rightInsetVp: 0 };
  }
  const snapW: number = Number(dims[0]);
  const snapH: number = Number(dims[1]);
  if (!Number.isFinite(snapW) || !Number.isFinite(snapH) || snapW <= 0 || snapH <= 0) {
    return { leftInsetVp: 0, rightInsetVp: 0 };
  }
  if (Number.isFinite(curWinW) && Number.isFinite(curWinH) && curWinW > 100 && curWinH > 100) {
    const snapLandscape: boolean = snapW > snapH;
    const curLandscape: boolean = curWinW > curWinH;
    if (snapLandscape !== curLandscape) {
      return { leftInsetVp: 0, rightInsetVp: 0 };
    }
  }
  const rightRect: number[] = parseSideCutoutToken(segs[2]);
  const leftRect: number[] = parseSideCutoutToken(segs[3]);
  let leftInset: number = 0;
  if (leftRect[2] > 0 && leftRect[3] > 0) {
    leftInset = Math.min(BIG_IMAGE_CUTOUT_MAX_VP, Math.max(0, Math.ceil(leftRect[0] + leftRect[2])));
  }
  let rightInset: number = 0;
  if (rightRect[2] > 0 && rightRect[3] > 0) {
    const edgeDepth: number = snapW > rightRect[0] ? (snapW - rightRect[0]) : rightRect[2];
    rightInset = Math.min(BIG_IMAGE_CUTOUT_MAX_VP, Math.max(0, Math.ceil(edgeDepth)));
  }
  return { leftInsetVp: leftInset, rightInsetVp: rightInset };
}

/**
 * 估算多图底部圆点指示胶囊宽度（vp）：左右各 10vp 内边距 + 16vp 当前点 + (N-1)*(6vp 点 + 6vp 间距)。
 */
export function estimateBigImageDotsWidthVp(imageCount: number): number {
  const safeCount: number = Number.isFinite(imageCount) ? Math.floor(imageCount) : 0;
  if (safeCount <= 1) {
    return 0;
  }
  return 20 + 16 + (safeCount - 1) * 12;
}

/**
 * 计算全屏大图查看器贴角悬浮操作栏的跨端布局几何（直板手机 / 横屏手机 / 折叠屏 / 平板 / 2in1）：
 * - 画质切换按钮固定在左下角，保存与分享按钮组固定在右下角，彻底让开画面中下部核心字幕/配文区；
 * - 横屏存在侧边挖孔时自动避让摄像头开孔，保障 SaveButton 安全控件不被遮挡；
 * - 多图模式下优先把指示圆点内联在左右角按钮中间空隙，极窄屏多图自动退避至上方一行防碰撞；
 * - 批量保存/分享提示改为右对齐置于右下按钮正上方，不顶高底部主按钮。
 */
export function resolveBigImageChromeLayout(input: BigImageChromeLayoutInput): BigImageChromeLayout {
  const winW: number = Number.isFinite(input.winW) && input.winW > 100 ? input.winW : 390;
  const winH: number = Number.isFinite(input.winH) && input.winH > 100 ? input.winH : 844;
  const safeBottomInset: number = Number.isFinite(input.bottomInset) && input.bottomInset > 0
    ? Math.ceil(input.bottomInset)
    : 0;
  const imageCount: number = Number.isFinite(input.imageCount) && input.imageCount > 0
    ? Math.floor(input.imageCount)
    : 0;
  const batchCount: number = Number.isFinite(input.batchCount) && input.batchCount > 0
    ? Math.floor(input.batchCount)
    : 0;
  const busy: boolean = input.saving || input.sharing === true;
  const hasShareBtn: boolean = input.hasShareBtn === true;

  const basePad: number = winW >= BIG_IMAGE_WIDE_BREAKPOINT_VP
    ? BIG_IMAGE_BASE_EDGE_PAD_WIDE_VP
    : BIG_IMAGE_BASE_EDGE_PAD_COMPACT_VP;
  const cutoutSides: BigImageCutoutSideInsets = extractBigImageCutoutSideInsets(
    input.cutoutBoundsRaw,
    winW,
    winH
  );
  const leftPad: number = cutoutSides.leftInsetVp > 0
    ? Math.max(basePad, cutoutSides.leftInsetVp + BIG_IMAGE_CUTOUT_EXTRA_GAP_VP)
    : basePad;
  const rightPad: number = cutoutSides.rightInsetVp > 0
    ? Math.max(basePad, cutoutSides.rightInsetVp + BIG_IMAGE_CUTOUT_EXTRA_GAP_VP)
    : basePad;

  const innerTopPad: number = 8;
  const innerBottomPad: number = 6;
  const bottomOffset: number = Math.max(6, safeBottomInset);
  const actionBtnHeight: number = BIG_IMAGE_ACTION_BTN_HEIGHT_VP;

  const showDots: boolean = imageCount > 1 && imageCount <= 9;
  const dotsW: number = showDots ? estimateBigImageDotsWidthVp(imageCount) : 0;
  const leftReserved: number = leftPad + (input.canSwitchQuality ? BIG_IMAGE_QUALITY_BTN_RESERVE_VP : 0);
  const rightReserved: number = rightPad + BIG_IMAGE_SAVE_BTN_RESERVE_VP + (hasShareBtn ? BIG_IMAGE_SHARE_BTN_RESERVE_VP : 0);
  const symmetricCenterSpan: number = winW - 2 * Math.max(leftReserved, rightReserved);
  const dotsInline: boolean = showDots && symmetricCenterSpan >= (dotsW + BIG_IMAGE_DOTS_SAFE_GAP_VP);

  const statusAlignRight: boolean = busy || !input.canSwitchQuality;
  const showBatchHint: boolean = batchCount > 1 && !busy && !input.saveMenuOpen && !input.qualityMenuOpen;

  let stackedExtra: number = 0;
  if (showDots && !dotsInline) {
    stackedExtra += 8 + 20;
  }
  if (busy || input.loadingHd) {
    stackedExtra += 8 + 36;
  }
  if (input.saveMenuOpen && !busy) {
    // 单图操作浮层含 2 行（相册/另存位置 + 存至下载/分享），多图含 3 行（相册 + 另存位置 + 分享），确保原生光感 Tabs 宿主不裁切顶边
    stackedExtra += 8 + (hasShareBtn && batchCount > 1 ? 196 : 148);
  } else if (input.qualityMenuOpen && input.canSwitchQuality) {
    stackedExtra += 8 + 48;
  }
  if (showBatchHint) {
    stackedExtra += 8 + 26;
  }

  const bottomHostHeight: number = innerTopPad + actionBtnHeight + stackedExtra + innerBottomPad + 4;
  const idleStackedForAvoid: number = (showDots && !dotsInline ? 28 : 0) + (batchCount > 1 ? 30 : 0);
  const bottomChromeInset: number = bottomOffset + innerBottomPad + actionBtnHeight + idleStackedForAvoid + 12;

  return {
    leftPad: leftPad,
    rightPad: rightPad,
    bottomOffset: bottomOffset,
    innerTopPad: innerTopPad,
    innerBottomPad: innerBottomPad,
    actionBtnHeight: actionBtnHeight,
    showDots: showDots,
    dotsInline: dotsInline,
    statusAlignRight: statusAlignRight,
    showBatchHint: showBatchHint,
    bottomHostHeight: bottomHostHeight,
    bottomChromeInset: bottomChromeInset
  };
}
