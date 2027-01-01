/**
 * 播放页顶部控制栏横向安全边距、标题单行规范化与渐进宽度预算规则（零鸿蒙 SDK 依赖，可直接在 Node 回归单测验证）：
 * - 对齐底栏 `geoPlayerBottomRow2Layout` 的工程范式，为顶栏建立显式宽度预算与多档渐进让位机制；
 * - 为视频标题预留独立左右呼吸间距与最低可读宽度，杜绝标题贴近返回键、被右排 `.flexShrink(0)` 胶囊压扁至 0vp
 *   或将最右侧「更多」按钮挤出屏幕右边界裁切；
 * - 横屏全屏下结合 `TYPE_CUTOUT` 2D 纵向相交判定避让左上/右上角物理开孔，直板机侧面居中挖孔零误判、零多余内缩。
 */

import { CutoutRectVp, WindowCutoutSnapshot } from '../../common/SafeArea';
import {
  PlayerControlLayoutConfig,
  PlayerControlMetrics,
  resolveFsTopSidePad,
  scaleControlDim
} from './PlayerControlLayout';

/** 顶栏单行标题规范化：去除首尾空白并将内嵌换行/制表符折叠为单空格，防止 `maxLines(1)` 首行截断空白。 */
export function normalizePlayerTopBarTitle(raw: string | undefined | null): string {
  if (raw === undefined || raw === null) {
    return '';
  }
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return '';
  }
  let out: string = '';
  let prevWs: boolean = false;
  for (let i = 0; i < trimmed.length; i++) {
    const code: number = trimmed.charCodeAt(i);
    const isWs: boolean = code === 32 || code === 9 || code === 10 || code === 13 || code === 160;
    if (isWs) {
      if (!prevWs) {
        out += ' ';
        prevWs = true;
      }
    } else {
      out += trimmed.charAt(i);
      prevWs = false;
    }
  }
  return out.trim();
}

/** 拥挤顶栏下画面比例文案精简映射（保留完整语义同时释放约 26~30vp 水平宽度）。 */
export function compactPlayerAspectLabel(fullLabel: string): string {
  if (fullLabel === '默认适应') {
    return '适应';
  }
  if (fullLabel === '裁剪填充') {
    return '填充';
  }
  if (fullLabel === '拉伸铺满') {
    return '拉伸';
  }
  return fullLabel;
}

export interface PlayerTopBarSidePadsInput {
  isLandscapeFs: boolean;
  multiWindow: boolean;
  layout: PlayerControlLayoutConfig;
  winW: number;
  winH: number;
  topPadVp: number;
  topRowH: number;
  cutout: WindowCutoutSnapshot | null;
}

export interface PlayerTopBarSidePads {
  left: number;
  right: number;
}

function isCutoutFreshForWindow(snap: WindowCutoutSnapshot, winW: number, winH: number): boolean {
  if (!Number.isFinite(snap.winW) || !Number.isFinite(snap.winH) || snap.winW <= 100 || snap.winH <= 100) {
    return false;
  }
  if (Number.isFinite(winW) && Number.isFinite(winH) && winW > 100 && winH > 100) {
    if (Math.abs(snap.winW - winW) > 80 || Math.abs(snap.winH - winH) > 80) {
      return false;
    }
  }
  return true;
}

/**
 * 解析顶栏左右安全内边距（vp）：
 * - 非横屏全屏或多窗模式严格沿用 `resolveFsTopSidePad`（10vp / 用户设置）；
 * - 横屏全屏下仅当物理摄像头挖孔与顶栏主行 `[topPadVp, topPadVp + topRowH]` 在纵向真实相交且落于左右边缘带时，
 *   自动扩展对应侧安全边距（`rRight + 8` / `winW - rLeft + 8`，上限 `min(72, 14% 窗宽)`），
 *   直板手机常规侧面居中挖孔不与顶栏 Y 区间相交，严格保持原边距零回归。
 */
export function resolvePlayerTopBarHorizontalPads(input: PlayerTopBarSidePadsInput): PlayerTopBarSidePads {
  const baseSide: number = resolveFsTopSidePad(input.isLandscapeFs, input.layout);
  if (!input.isLandscapeFs || input.multiWindow || input.cutout === null) {
    return { left: baseSide, right: baseSide };
  }
  const snap: WindowCutoutSnapshot = input.cutout;
  if (!isCutoutFreshForWindow(snap, input.winW, input.winH)) {
    return { left: baseSide, right: baseSide };
  }
  const winW: number = snap.winW;
  const winH: number = snap.winH;
  const barTop: number = Number.isFinite(input.topPadVp) && input.topPadVp >= 0 ? input.topPadVp : 10;
  const barH: number = Number.isFinite(input.topRowH) && input.topRowH > 0 ? input.topRowH : 42;
  const barBot: number = barTop + barH;
  const clearGap: number = 8;
  const maxSidePad: number = Math.max(baseSide, Math.min(72, Math.floor(winW * 0.14)));

  let leftPad: number = baseSide;
  let rightPad: number = baseSide;
  const rects: CutoutRectVp[] = [snap.left, snap.right, snap.top];
  for (let i = 0; i < rects.length; i++) {
    const r: CutoutRectVp = rects[i];
    if (!Number.isFinite(r.width) || !Number.isFinite(r.height) || r.width <= 0 || r.height <= 0) {
      continue;
    }
    const rLeft: number = Math.max(0, Number.isFinite(r.left) ? r.left : 0);
    const rTop: number = Math.max(0, Number.isFinite(r.top) ? r.top : 0);
    const rRight: number = Math.min(winW, rLeft + r.width);
    const rBottom: number = Math.min(winH, rTop + r.height);
    if (rRight <= rLeft || rBottom <= rTop) {
      continue;
    }
    // 严格 2D 纵向相交判定：忽略直板机侧面居中挖孔（rTop >> barBot）
    const overlapsY: boolean = (barBot + 4) > rTop && (barTop - 4) < rBottom;
    if (!overlapsY) {
      continue;
    }
    // 左侧边缘带开孔（且宽度不超过 28% 屏宽，排除居中顶刘海误伤左侧边距）
    if (rLeft <= leftPad + 16 && rRight < winW * 0.28) {
      const needLeft: number = Math.min(maxSidePad, Math.ceil(rRight) + clearGap);
      if (needLeft > leftPad) {
        leftPad = needLeft;
      }
    }
    // 右侧边缘带开孔
    if (rRight >= (winW - rightPad - 16) && rLeft > winW * 0.72) {
      const needRight: number = Math.min(maxSidePad, Math.ceil(winW - rLeft) + clearGap);
      if (needRight > rightPad) {
        rightPad = needRight;
      }
    }
  }

  return { left: leftPad, right: rightPad };
}

export interface PlayerTopBarLayoutInput {
  stageW: number;
  /** 横屏全屏居中画面的实际宽度（vp），仅标题及与其对齐的第二行需要。 */
  videoBoxWidth?: number;
  sidePadLeft: number;
  sidePadRight: number;
  isFullscreen: boolean;
  isWideFullscreenBar: boolean;
  isCleanTitleBar: boolean;
  showTitle: boolean;
  metrics: PlayerControlMetrics;
  hasHomeBtn: boolean;
  wantFsStatusLeft: boolean;
  wantFsStatusRight: boolean;
  fsStatusItemCount: number;
  wantOnlineInline: boolean;
  onlineTextLen: number;
  wantDanmakuCount: boolean;
  danmakuCountTextLen: number;
  wantFsCommentBtn: boolean;
  fsCommentDrawerOpen: boolean;
  wantTopStoryPill: boolean;
  wantDanmakuCtrl: boolean;
  wantVr: boolean;
  wantQuality: boolean;
  qualityTextLen: number;
  wantSpeed: boolean;
  wantSubtitle: boolean;
  subtitleTextLen: number;
  wantAspect: boolean;
  aspectTextLen: number;
  wantCast: boolean;
  isCasting: boolean;
  wantQuickAudio: boolean;
  wantScreenshot: boolean;
  wantSleepInline: boolean;
  sleepTextLen: number;
}

export interface PlayerTopBarLayout {
  /** 0 = 原生宽松, 1 = 次要状态胶囊下沉二行并微收间距, 2 = 精简胶囊文案保标题, 3 = 窄宽/经典高密度按优先级让位 */
  compactTier: number;
  rowSpace: number;
  pillPadH: number;
  /** 标题容器左侧呼吸留白（叠加 `rowSpace` 形成与返回/首页键的稳定安全间距，防止紧贴返回箭头） */
  titlePadLeft: number;
  /** 标题容器右侧呼吸留白（叠加 `rowSpace` 与右排胶囊清晰分隔） */
  titlePadRight: number;
  showFsStatusLeft: boolean;
  demoteFsStatusLeftToSecondRow: boolean;
  showFsStatusRight: boolean;
  demoteFsStatusRightToSecondRow: boolean;
  showOnlineInline: boolean;
  demoteOnlineToSecondRow: boolean;
  showDanmakuCount: boolean;
  showFsCommentBtn: boolean;
  compactFsCommentIconOnly: boolean;
  showTopStoryPill: boolean;
  showDanmakuCtrl: boolean;
  showDanmakuGear: boolean;
  showVr: boolean;
  showQuality: boolean;
  showSpeed: boolean;
  showSubtitle: boolean;
  compactSubtitleLabel: boolean;
  showAspect: boolean;
  compactAspectLabel: boolean;
  showCast: boolean;
  showQuickAudio: boolean;
  showScreenshot: boolean;
  showSleepInline: boolean;
  demoteSleepToSecondRow: boolean;
  estimatedFixedWidth: number;
  availableTitleWidth: number;
  /** 相对顶栏内容区的标题起点，供第二行观看人数对齐。 */
  titleOffset: number;
  minProtectedTitleWidth: number;
  usableWidth: number;
}

function estimateTextVisualWidth(charLen: number, fontSize: number, cjkHeavy: boolean): number {
  const safeLen: number = Math.max(1, charLen);
  const ratio: number = cjkHeavy ? 1.02 : 0.68;
  return Math.ceil(safeLen * fontSize * ratio);
}

function estimateFsStatusPillWidth(itemCount: number, wideBar: boolean, scale: number, minimal: boolean): number {
  const c: number = Math.max(1, Math.min(3, Math.round(itemCount)));
  const base: number = c === 1 ? (wideBar ? 74 : 64) : (c === 2 ? (wideBar ? 132 : 114) : (wideBar ? 190 : 166));
  return Math.ceil(scaleControlDim(base, scale * (minimal ? 0.88 : 1.0), 48, 236));
}

function resolveMinProtectedTitleWidth(showTitle: boolean, usableW: number, isFullscreen: boolean): number {
  if (!showTitle) {
    return 0;
  }
  if (usableW >= 620) {
    return 136;
  }
  if (usableW >= 420) {
    return 100;
  }
  return isFullscreen ? 76 : 64;
}

interface TopBarCandidateState {
  rowSpace: number;
  pillPadH: number;
  titlePadLeft: number;
  titlePadRight: number;
  showFsStatusLeft: boolean;
  showFsStatusRight: boolean;
  showOnlineInline: boolean;
  showDanmakuCount: boolean;
  showFsCommentBtn: boolean;
  compactFsCommentIconOnly: boolean;
  showTopStoryPill: boolean;
  showDanmakuCtrl: boolean;
  showDanmakuGear: boolean;
  showVr: boolean;
  showQuality: boolean;
  showSpeed: boolean;
  showSubtitle: boolean;
  compactSubtitleLabel: boolean;
  showAspect: boolean;
  compactAspectLabel: boolean;
  showCast: boolean;
  showQuickAudio: boolean;
  showScreenshot: boolean;
  showSleepInline: boolean;
}

function titleSlotOffset(input: PlayerTopBarLayoutInput, st: TopBarCandidateState): number {
  const m: PlayerControlMetrics = input.metrics;
  let offset: number = m.topBackSize + st.rowSpace;
  if (input.hasHomeBtn) {
    offset += m.topHomeSize + st.rowSpace;
  }
  if (st.showFsStatusLeft) {
    offset += estimateFsStatusPillWidth(input.fsStatusItemCount, input.isWideFullscreenBar,
      m.scale, m.minimalChrome) + st.rowSpace;
  }
  return offset;
}

function estimateTopBarFixedWidth(input: PlayerTopBarLayoutInput, st: TopBarCandidateState): number {
  const m: PlayerControlMetrics = input.metrics;
  const fontScaleGuard: number = 1.06;
  // 标题左侧按钮与间距已计入前缀，余下标题槽和更多键。
  let width: number = titleSlotOffset(input, st) + m.topActionSize;
  let childCount: number = 2;
  if (st.showOnlineInline) {
    const onlineRawW: number = m.onlinePadH * 2 + m.onlineDotSize + (input.isWideFullscreenBar ? 5 : 4) +
      Math.ceil(estimateTextVisualWidth(Math.max(4, input.onlineTextLen), m.onlineFont, false) * fontScaleGuard);
    width += Math.min(m.onlineMaxWidth, onlineRawW);
    childCount += 1;
  }
  if (st.showDanmakuCount) {
    width += m.topDanmakuCountPadH * 2 +
      Math.ceil(estimateTextVisualWidth(Math.max(4, input.danmakuCountTextLen), m.topDanmakuCountFont, false) * fontScaleGuard);
    childCount += 1;
  }
  if (st.showFsCommentBtn) {
    if (st.compactFsCommentIconOnly) {
      width += m.topActionSize;
    } else {
      width += st.pillPadH * 2 + m.topPillFont + 4 + Math.ceil(m.topPillFont * 2.1 * fontScaleGuard);
    }
    childCount += 1;
  }
  if (st.showTopStoryPill) {
    width += st.pillPadH * 2 + Math.ceil(m.topPillFont * 3.1 * fontScaleGuard);
    childCount += 1;
  }
  if (st.showDanmakuCtrl) {
    const dmLeftPad: number = st.pillPadH + 1;
    const dmRightPad: number = st.showDanmakuGear
      ? (input.isWideFullscreenBar ? Math.min(9, st.pillPadH) : Math.min(6, st.pillPadH))
      : (st.pillPadH + 1);
    let dmW: number = dmLeftPad + Math.ceil(m.topPillFont * 1.15 * fontScaleGuard) + dmRightPad;
    if (st.showDanmakuGear) {
      dmW += 1 + m.topGearSize;
    }
    width += dmW;
    childCount += 1;
  }
  if (st.showVr) {
    width += st.pillPadH * 2 + Math.ceil(m.topPillFont * 2.4 * fontScaleGuard);
    childCount += 1;
  }
  if (st.showQuality) {
    const qLen: number = Math.max(3, input.qualityTextLen);
    width += st.pillPadH * 2 + Math.ceil(qLen * m.topPillFont * 0.66 * fontScaleGuard);
    childCount += 1;
  }
  if (st.showSpeed) {
    width += st.pillPadH * 2 + Math.ceil(m.topPillFont * 2.3 * fontScaleGuard);
    childCount += 1;
  }
  if (st.showSubtitle) {
    const subChars: number = st.compactSubtitleLabel ? 2 : Math.max(2, input.subtitleTextLen);
    const subFactor: number = st.compactSubtitleLabel ? 2.15 : (subChars >= 4 ? 3.4 : 2.85);
    width += st.pillPadH * 2 + Math.ceil(m.topPillFont * subFactor * fontScaleGuard);
    childCount += 1;
  }
  if (st.showAspect) {
    const aspChars: number = st.compactAspectLabel ? 2 : Math.max(2, input.aspectTextLen);
    width += st.pillPadH * 2 + Math.ceil(aspChars * m.topPillFont * 0.98 * fontScaleGuard);
    childCount += 1;
  }
  if (st.showCast) {
    width += m.topActionSize;
    childCount += 1;
  }
  if (st.showFsStatusRight) {
    width += estimateFsStatusPillWidth(input.fsStatusItemCount, input.isWideFullscreenBar, m.scale, m.minimalChrome);
    childCount += 1;
  }
  if (st.showQuickAudio) {
    width += m.topActionSize;
    childCount += 1;
  }
  if (st.showScreenshot) {
    width += m.topActionSize;
    childCount += 1;
  }
  if (st.showSleepInline) {
    width += st.pillPadH * 2 + m.topPillFont + 4 +
      Math.ceil(Math.max(3, input.sleepTextLen) * m.topPillFont * 0.62 * fontScaleGuard);
    childCount += 1;
  }

  return Math.ceil(width + Math.max(0, childCount - 1) * st.rowSpace);
}

function safeTopBarSidePad(value: number): number {
  return Number.isFinite(value) && value >= 0 ? value : 10;
}

function finalizeTopBarLayout(
  input: PlayerTopBarLayoutInput,
  tier: number,
  st: TopBarCandidateState,
  usableW: number,
  minTitleW: number
): PlayerTopBarLayout {
  const fixedW: number = estimateTopBarFixedWidth(input, st);
  const prefix: number = titleSlotOffset(input, st);
  const slotWidth: number = usableW - fixedW;
  let titleLeft: number = input.showTitle ? st.titlePadLeft : 0;
  let titleRight: number = input.showTitle ? st.titlePadRight : 0;
  const videoW: number = input.videoBoxWidth ?? 0;
  if (input.showTitle && input.isFullscreen && Number.isFinite(input.stageW) && videoW > 0 && videoW < input.stageW) {
    // #882: 返回键锚定舞台，标题则避开居中画面两侧的黑边。只用标题余量，不挤走按钮或改变分档。
    const frameInset: number = Math.ceil((input.stageW - videoW) / 2) + 8;
    const slotLeft: number = safeTopBarSidePad(input.sidePadLeft) + prefix;
    const slotRight: number = slotLeft + slotWidth;
    const spare: number = Math.max(0, slotWidth - titleLeft - titleRight - minTitleW);
    const extraLeft: number = Math.min(spare, Math.max(0, frameInset - slotLeft - titleLeft));
    titleLeft += extraLeft;
    titleRight += Math.min(spare - extraLeft, Math.max(0, slotRight - titleRight - (input.stageW - frameInset)));
  }
  const availTitleW: number = input.showTitle ? Math.max(0, slotWidth - titleLeft - titleRight) : 0;
  return {
    compactTier: tier,
    rowSpace: st.rowSpace,
    pillPadH: st.pillPadH,
    titlePadLeft: titleLeft,
    titlePadRight: titleRight,
    showFsStatusLeft: st.showFsStatusLeft,
    demoteFsStatusLeftToSecondRow: input.wantFsStatusLeft && !st.showFsStatusLeft,
    showFsStatusRight: st.showFsStatusRight,
    demoteFsStatusRightToSecondRow: input.wantFsStatusRight && !st.showFsStatusRight,
    showOnlineInline: st.showOnlineInline,
    demoteOnlineToSecondRow: input.wantOnlineInline && !st.showOnlineInline,
    showDanmakuCount: st.showDanmakuCount,
    showFsCommentBtn: st.showFsCommentBtn,
    compactFsCommentIconOnly: st.compactFsCommentIconOnly,
    showTopStoryPill: st.showTopStoryPill,
    showDanmakuCtrl: st.showDanmakuCtrl,
    showDanmakuGear: st.showDanmakuGear,
    showVr: st.showVr,
    showQuality: st.showQuality,
    showSpeed: st.showSpeed,
    showSubtitle: st.showSubtitle,
    compactSubtitleLabel: st.compactSubtitleLabel,
    showAspect: st.showAspect,
    compactAspectLabel: st.compactAspectLabel,
    showCast: st.showCast,
    showQuickAudio: st.showQuickAudio,
    showScreenshot: st.showScreenshot,
    showSleepInline: st.showSleepInline,
    demoteSleepToSecondRow: input.wantSleepInline && !st.showSleepInline,
    estimatedFixedWidth: fixedW,
    titleOffset: prefix + titleLeft,
    availableTitleWidth: availTitleW,
    minProtectedTitleWidth: minTitleW,
    usableWidth: usableW
  };
}

/**
 * 为播放页顶部控制栏建立渐进宽度预算（对齐底栏 `geoPlayerBottomRow2Layout`）：
 * - Tier 0：宽松充裕（如默认简洁顶栏 823vp），零改动全部按钮，仅叠加标题左右呼吸间距（防紧贴返回箭头）；
 * - Tier 1：先将可下沉二行的信息胶囊（同时在看 / 全屏状态 / 睡眠定时）优雅退回第二行，并微收行间距与胶囊内边距；
 * - Tier 2：精简长文案胶囊（「评论」收起为消息图标圆钮、「AI字幕」->「字幕」、「默认适应」->「适应」），保留全功能直达同时释放大量标题宽度；
 * - Tier 3：极窄分栏（如经典顶栏展开横屏评论栏 477vp / 竖屏全屏 / 125% 大号缩放）按低优先到高优先逐项让位（所有收纳项仍在「更多」工具箱或底栏可用），
 *   始终确保返回键、受保护标题区与最右侧「更多」键 100% 落在屏幕安全边界内。
 */
export function resolvePlayerTopBarLayout(input: PlayerTopBarLayoutInput): PlayerTopBarLayout {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 100
    ? input.stageW
    : (input.isFullscreen ? 800 : 390);
  const safeLeft: number = safeTopBarSidePad(input.sidePadLeft);
  const safeRight: number = safeTopBarSidePad(input.sidePadRight);
  const usableW: number = Math.max(160, Math.floor(safeW - safeLeft - safeRight));
  const m: PlayerControlMetrics = input.metrics;
  const minTitleW: number = resolveMinProtectedTitleWidth(input.showTitle, usableW, input.isFullscreen);

  const computeTitlePadLeft = (rowSpace: number): number => {
    if (!input.showTitle) {
      return 0;
    }
    // 保证「返回键右缘 -> 标题首字」总视觉呼吸间距：宽横屏 >= 12vp，窄屏/分栏 >= 9vp
    const targetGap: number = input.isWideFullscreenBar ? 12 : (input.isFullscreen ? 10 : 8);
    return Math.max(2, Math.round(targetGap - rowSpace));
  };
  const computeTitlePadRight = (rowSpace: number): number => {
    if (!input.showTitle) {
      return 0;
    }
    const targetGap: number = input.isWideFullscreenBar ? 10 : 8;
    return Math.max(2, Math.round(targetGap - rowSpace));
  };

  const st: TopBarCandidateState = {
    rowSpace: m.topRowSpace,
    pillPadH: m.topPillPadH,
    titlePadLeft: computeTitlePadLeft(m.topRowSpace),
    titlePadRight: computeTitlePadRight(m.topRowSpace),
    showFsStatusLeft: input.wantFsStatusLeft,
    showFsStatusRight: input.wantFsStatusRight,
    showOnlineInline: input.wantOnlineInline,
    showDanmakuCount: input.wantDanmakuCount,
    showFsCommentBtn: input.wantFsCommentBtn,
    compactFsCommentIconOnly: false,
    showTopStoryPill: input.wantTopStoryPill,
    showDanmakuCtrl: input.wantDanmakuCtrl,
    showDanmakuGear: true,
    showVr: input.wantVr,
    showQuality: input.wantQuality,
    showSpeed: input.wantSpeed,
    showSubtitle: input.wantSubtitle,
    compactSubtitleLabel: false,
    showAspect: input.wantAspect,
    compactAspectLabel: false,
    showCast: input.wantCast,
    showQuickAudio: input.wantQuickAudio,
    showScreenshot: input.wantScreenshot,
    showSleepInline: input.wantSleepInline
  };

  const fits = (): boolean => {
    const fixedW: number = estimateTopBarFixedWidth(input, st);
    const titleInsetW: number = input.showTitle ? (st.titlePadLeft + st.titlePadRight) : 0;
    return (fixedW + titleInsetW + minTitleW) <= (usableW - 2);
  };

  // Tier 0: 原生宽松配置
  if (fits()) {
    return finalizeTopBarLayout(input, 0, st, usableW, minTitleW);
  }

  // Tier 1: 下沉可落入第二行的状态/人数/定时胶囊 + 适度收紧行距与胶囊水平内边距
  if (st.showOnlineInline) {
    st.showOnlineInline = false;
    if (fits()) {
      return finalizeTopBarLayout(input, 1, st, usableW, minTitleW);
    }
  }
  if (st.showFsStatusRight) {
    st.showFsStatusRight = false;
    if (fits()) {
      return finalizeTopBarLayout(input, 1, st, usableW, minTitleW);
    }
  }
  if (st.showSleepInline) {
    st.showSleepInline = false;
    if (fits()) {
      return finalizeTopBarLayout(input, 1, st, usableW, minTitleW);
    }
  }
  if (st.showFsStatusLeft) {
    st.showFsStatusLeft = false;
    if (fits()) {
      return finalizeTopBarLayout(input, 1, st, usableW, minTitleW);
    }
  }
  st.rowSpace = Math.min(st.rowSpace, input.isWideFullscreenBar ? 7 : 5);
  st.pillPadH = Math.min(st.pillPadH, input.isWideFullscreenBar ? 8.5 : 6.5);
  st.titlePadLeft = computeTitlePadLeft(st.rowSpace);
  st.titlePadRight = computeTitlePadRight(st.rowSpace);
  if (fits()) {
    return finalizeTopBarLayout(input, 1, st, usableW, minTitleW);
  }

  // Tier 2: 精简长文案胶囊（评论 -> 图标圆钮、默认适应 -> 适应、AI字幕 -> 字幕、弹幕齿轮按需收纳）
  if (st.showAspect) {
    st.compactAspectLabel = true;
    if (fits()) {
      return finalizeTopBarLayout(input, 2, st, usableW, minTitleW);
    }
  }
  if (st.showSubtitle) {
    st.compactSubtitleLabel = true;
    if (fits()) {
      return finalizeTopBarLayout(input, 2, st, usableW, minTitleW);
    }
  }
  if (st.showFsCommentBtn) {
    st.compactFsCommentIconOnly = true;
    if (fits()) {
      return finalizeTopBarLayout(input, 2, st, usableW, minTitleW);
    }
  }
  st.rowSpace = Math.min(st.rowSpace, input.isWideFullscreenBar ? 6 : 4);
  st.pillPadH = Math.min(st.pillPadH, input.isWideFullscreenBar ? 7 : 5.5);
  st.titlePadLeft = computeTitlePadLeft(st.rowSpace);
  st.titlePadRight = computeTitlePadRight(st.rowSpace);
  if (fits()) {
    return finalizeTopBarLayout(input, 2, st, usableW, minTitleW);
  }
  if (st.showDanmakuCtrl) {
    st.showDanmakuGear = false;
    if (fits()) {
      return finalizeTopBarLayout(input, 2, st, usableW, minTitleW);
    }
  }

  // Tier 3: 极限宽度 / 经典顶栏展开横屏评论栏时按优先级收纳次要入口（全部入口仍可在「更多」工具箱一键触达）
  st.rowSpace = Math.min(st.rowSpace, 4);
  st.pillPadH = Math.min(st.pillPadH, 5);
  st.titlePadLeft = computeTitlePadLeft(st.rowSpace);
  st.titlePadRight = computeTitlePadRight(st.rowSpace);

  const dropOrder: Array<() => boolean> = [
    (): boolean => { if (st.showDanmakuCount) { st.showDanmakuCount = false; return true; } return false; },
    (): boolean => { if (st.showAspect) { st.showAspect = false; return true; } return false; },
    (): boolean => { if (st.showTopStoryPill) { st.showTopStoryPill = false; return true; } return false; },
    (): boolean => { if (st.showCast && !input.isCasting) { st.showCast = false; return true; } return false; },
    (): boolean => { if (st.showScreenshot) { st.showScreenshot = false; return true; } return false; },
    (): boolean => { if (st.showQuickAudio) { st.showQuickAudio = false; return true; } return false; },
    (): boolean => { if (st.showSubtitle) { st.showSubtitle = false; return true; } return false; },
    (): boolean => { if (st.showSpeed) { st.showSpeed = false; return true; } return false; },
    (): boolean => { if (st.showVr) { st.showVr = false; return true; } return false; },
    (): boolean => { if (st.showDanmakuCtrl) { st.showDanmakuCtrl = false; return true; } return false; },
    (): boolean => { if (st.showQuality) { st.showQuality = false; return true; } return false; },
    (): boolean => { if (st.showFsCommentBtn && !input.fsCommentDrawerOpen) { st.showFsCommentBtn = false; return true; } return false; },
    (): boolean => { if (st.showCast) { st.showCast = false; return true; } return false; }
  ];

  for (let i = 0; i < dropOrder.length; i++) {
    if (dropOrder[i]() && fits()) {
      return finalizeTopBarLayout(input, 3, st, usableW, minTitleW);
    }
  }

  return finalizeTopBarLayout(input, 3, st, usableW, minTitleW);
}

/** 直播间顶栏全屏标题左右呼吸留白（与点播顶栏保持一致，防直播标题贴近返回箭头或主播胶囊）。 */
export function resolveLiveTopTitlePads(rowSpace: number): PlayerTopBarSidePads {
  const safeSpace: number = Number.isFinite(rowSpace) && rowSpace >= 0 ? rowSpace : 8;
  return {
    left: Math.max(2, Math.round(10 - safeSpace)),
    right: Math.max(2, Math.round(8 - safeSpace))
  };
}
