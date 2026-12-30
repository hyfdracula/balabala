/**
 * 主壳顶栏（动态 / 我的 / 听）统一几何预算与防裁切求解器（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * 1. 严格按真实视口宽度、水平边距、系统字体缩放与自定义扩展按钮数量计算每个元素的安全占用宽度；
 * 2. 默认场景（无自定义顶栏图标或宽屏/折叠屏/平板）100% 命中原版无损规格，零感知改动既有视觉；
 * 3. 拥挤场景（如 391vp 直板机 + 顶栏放置搜索/消息等 2~3 个图标，或大字体缩放）逐级平滑收紧圆钮尺寸、间距、标题/文字胶囊内边距与分段条档位，优先让全部图标在一屏内完整可见且零裁切；
 * 4. 极窄屏/满配图标场景（如 360vp + 3~4 扩展钮、320vp 自由小窗或选中 UP 主态叠加多图标）：
 *    - 动态全部态优先给右侧所有圆钮留足空间并将「全部/视频/专栏」分段胶囊切换为胶囊内横滑；
 *    - 若连最小可读分段宽度或最小标题宽度都无法放下，则启用整条顶栏单层横向滚动（同时关闭内层分段横滑，杜绝水平 Scroll 嵌套手势冲突），确保最右侧图标永不裁切失联。
 */

export interface DynamicTopBarLayoutInput {
  winWidthVp: number;
  pagePadVp: number;
  topBarWidth: string;
  loggedIn: boolean;
  selectedUp: boolean;
  extraBtnCount: number;
  fontScale?: number;
}

export interface DynamicTopBarLayout {
  btnSizeVp: number;
  iconSizeVp: number;
  gapVp: number;
  titleMaxWidthVp: number;
  titleHPadVp: number;
  titleFontSizeVp: number;
  titleHeightVp: number;
  segmentSizePreset: string;
  segmentMaxWidthVp: number;
  segmentScrollable: boolean;
  textPillHPadVp: number;
  textPillHeightVp: number;
  barScrollable: boolean;
}

export interface MineTopBarLayoutInput {
  winWidthVp: number;
  pagePadVp: number;
  extraBtnCount: number;
  hasNativeMsg: boolean;
  fontScale?: number;
}

export interface MineTopBarLayout {
  btnSizeVp: number;
  iconSizeVp: number;
  gapVp: number;
  titleMaxWidthVp: number;
  titleHPadVp: number;
  titleFontSizeVp: number;
  titleHeightVp: number;
  xiaoxingHPadVp: number;
  xiaoxingHeightVp: number;
  barScrollable: boolean;
}

export interface ListenTopBarLayoutInput {
  winWidthVp: number;
  pagePadVp: number;
  topBarWidth: string;
  audioActive: boolean;
  extraBtnCount: number;
  mdBreakpointVp: number;
  tabCount?: number;
}

export interface ListenTopBarLayout {
  btnSizeVp: number;
  iconSizeVp: number;
  gapVp: number;
  capsuleWidthVp: number;
  scrollable: boolean;
  equalWidth: boolean;
  sizePreset: string;
  barScrollable: boolean;
}

/** 预留 2vp 抗字体渲染差异缓冲（配合各胶囊 +1vp 取整与 1.01x 字符系数，真机实测严丝合缝） */
const BUDGET_SAFETY_MARGIN_VP: number = 2;
/** 字符视觉宽度乘数（两台真机/模拟器实测 HarmonyOS Sans 为 ~1.00x，留 1% 余量防粗体溢出） */
const CJK_CHAR_WIDTH_FACTOR: number = 1.01;
/** 分段胶囊启用内横滑时的最小可读宽度（至少完整展示 1.5~2 项 + 右侧滚动提示箭头） */
const DYN_MIN_SCROLL_SEGMENT_VP: number = 84;
/** 选中特定 UP 主态左侧标题胶囊的最小可读宽度 */
const DYN_UP_TITLE_MIN_VP: number = 76;
const DYN_UP_TITLE_MAX_VP: number = 210;
/** 听页 4 项分段胶囊启用内横滑时的最小可读宽度（5 项分段自动提升至 108vp） */
const LISTEN_MIN_SCROLL_CAPSULE_VP: number = 96;

interface DynTierCandidate {
  btnSize: number;
  gap: number;
  segPreset: string;
  titleHPad: number;
  titleFont: number;
  titleHeight: number;
}

interface MineTierCandidate {
  btnSize: number;
  gap: number;
  titleHPad: number;
  titleFont: number;
  titleHeight: number;
  xiaoxingHPad: number;
  xiaoxingHeight: number;
}

function normalizeWidthMode(raw: string): string {
  if (raw === 'fill' || raw === 'compact' || raw === 'mini') {
    return raw;
  }
  return 'standard';
}

function clampFontScale(raw: number | undefined, maxCap: number): number {
  if (raw === undefined || !Number.isFinite(raw) || raw <= 1.0) {
    return 1.0;
  }
  return Math.min(maxCap, raw);
}

function safeAvailWidth(winWidthVp: number, pagePadVp: number): number {
  const safeW: number = Number.isFinite(winWidthVp) && winWidthVp > 100 ? winWidthVp : 390;
  const safePad: number = Number.isFinite(pagePadVp) && pagePadVp >= 0 ? pagePadVp : 14;
  return Math.max(200, Math.floor(safeW - safePad * 2));
}

function iconSizeForBtn(btnSize: number, mineStyle: boolean = false): number {
  if (mineStyle) {
    if (btnSize <= 34) { return 16; }
    if (btnSize <= 36) { return 17; }
    if (btnSize <= 38) { return 18; }
    return 19;
  }
  if (btnSize <= 34) { return 15; }
  if (btnSize <= 36) { return 16; }
  if (btnSize <= 38) { return 17; }
  return 18;
}

/** 估算 2 字标题胶囊（「动态」/「我的」）宽度（含左右内边距与 1vp 边框/像素取整余量） */
export function estimateTwoCharTitlePillWidthVp(
  fontSizeVp: number,
  hPadVp: number,
  fontScale: number = 1.0
): number {
  const scale: number = clampFontScale(fontScale, 1.15);
  return Math.ceil(2 * fontSizeVp * CJK_CHAR_WIDTH_FACTOR * scale + hPadVp * 2) + 1;
}

/** 估算动态筛选分段胶囊（「全部 | 视频 | 专栏」，3 个双字项）自然总宽度 */
export function estimateDynFilterSegmentWidthVp(
  sizePreset: string,
  fontScale: number = 1.0
): number {
  const scale: number = clampFontScale(fontScale, 1.2);
  let fontSize: number = 12;
  let hPad: number = 11;
  let trackPad: number = 4;
  let itemGap: number = 2;
  if (sizePreset === 'mini') {
    fontSize = 11;
    hPad = 6;
    trackPad = 3;
    itemGap = 1;
  } else if (sizePreset === 'compact') {
    fontSize = 11.5;
    hPad = 8.5;
    trackPad = 3.5;
    itemGap = 1.5;
  }
  const itemW: number = 2 * fontSize * CJK_CHAR_WIDTH_FACTOR * scale + hPad * 2;
  return Math.ceil(3 * itemW + 2 * itemGap + 2 * trackPad) + 1;
}

/** 估算带前缀图标的 FloatingTextPill（「全部动态」4 字 /「问小行」3 字）自然宽度 */
export function estimateFloatingTextPillWidthVp(
  charCount: number,
  hasLeadingSymbol: boolean,
  hPadVp: number,
  fontScale: number = 1.0
): number {
  const scale: number = clampFontScale(fontScale, 1.15);
  const textW: number = charCount * 13 * CJK_CHAR_WIDTH_FACTOR * scale;
  const iconW: number = hasLeadingSymbol ? (13 * scale + 4) : 0;
  return Math.ceil(textW + iconW + hPadVp * 2) + 1;
}

function narrowerPreset(a: string, b: string): string {
  const rank = (p: string): number => (p === 'mini' ? 2 : (p === 'compact' ? 1 : 0));
  return rank(a) >= rank(b) ? a : b;
}

/**
 * 求解动态页顶栏（`ShellTopBar.dynamicTopBar`）完整布局规格：
 * 覆盖已登录全部动态、选中特定 UP 主、未登录三种状态。
 */
export function resolveDynamicTopBarLayout(input: DynamicTopBarLayoutInput): DynamicTopBarLayout {
  const safeW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const avail: number = safeAvailWidth(safeW, input.pagePadVp);
  const safeBudget: number = avail - BUDGET_SAFETY_MARGIN_VP;
  const mode: string = normalizeWidthMode(input.topBarWidth);
  const extraBtns: number = Number.isFinite(input.extraBtnCount) && input.extraBtnCount > 0
    ? Math.floor(input.extraBtnCount)
    : 0;
  const fontScale: number = input.fontScale !== undefined && Number.isFinite(input.fontScale)
    ? input.fontScale
    : 1.0;

  let baseBtn: number = 40;
  if (mode === 'mini' || safeW < 360) {
    baseBtn = 36;
  } else if (mode === 'compact') {
    baseBtn = 38;
  }

  let baseGap: number = safeW < 360 ? 5 : (safeW < 400 ? 6 : 8);
  if (extraBtns >= 2 && safeW < 420) {
    baseGap = Math.min(baseGap, 5);
  } else if (extraBtns > 0 && safeW < 400) {
    baseGap = Math.min(baseGap, 5);
  }

  let baseSegPreset: string = '';
  if (mode === 'mini' || safeW < 340) {
    baseSegPreset = 'mini';
  } else if (mode === 'compact' || safeW < 360) {
    baseSegPreset = 'compact';
  }

  // 分支 1：选中特定 UP 主态（左：UP 主双行标题胶囊；右：「全部动态」文字胶囊 + 布局切换 + 自定义扩展钮）
  if (input.selectedUp) {
    const totalBtns: number = 1 + extraBtns;
    const upTiers: Array<[number, number, number, number]> = [
      [baseBtn, baseGap, 14, 15],
      [Math.min(baseBtn, 38), Math.min(baseGap, 6), 13, 14],
      [Math.min(baseBtn, 36), Math.min(baseGap, 5), 12, 12],
      [34, Math.min(baseGap, 5), 11, 11],
      [34, 4, 10, 10]
    ];
    const minDesiredTitle: number = extraBtns > 0 ? DYN_UP_TITLE_MIN_VP : 96;
    for (let i = 0; i < upTiers.length; i++) {
      const btnSz: number = upTiers[i][0];
      const gap: number = upTiers[i][1];
      const textPillPad: number = upTiers[i][2];
      const titlePad: number = upTiers[i][3];
      const textPillW: number = estimateFloatingTextPillWidthVp(4, true, textPillPad, fontScale);
      // 布局：[UP 标题] -gap- [全部动态] -gap- [布局] -gap- [extra...] => 共 (1 + totalBtns) 个 gap
      const rightPlusGaps: number = textPillW + totalBtns * btnSz + (1 + totalBtns) * gap;
      const remTitle: number = safeBudget - rightPlusGaps;
      if (remTitle >= minDesiredTitle) {
        const clampedTitle: number = Math.max(DYN_UP_TITLE_MIN_VP, Math.min(DYN_UP_TITLE_MAX_VP, remTitle));
        return {
          btnSizeVp: btnSz,
          iconSizeVp: iconSizeForBtn(btnSz),
          gapVp: gap,
          titleMaxWidthVp: clampedTitle,
          titleHPadVp: titlePad,
          titleFontSizeVp: 14.5,
          titleHeightVp: 42,
          segmentSizePreset: baseSegPreset,
          segmentMaxWidthVp: 0,
          segmentScrollable: false,
          textPillHPadVp: textPillPad,
          textPillHeightVp: btnSz >= 38 ? 40 : (btnSz >= 36 ? 38 : 36),
          barScrollable: false
        };
      }
    }
    // 极限兜底：单行放不下最小 UP 标题 + 右侧按钮，启用整条顶栏横滑
    return {
      btnSizeVp: 34,
      iconSizeVp: iconSizeForBtn(34),
      gapVp: 4,
      titleMaxWidthVp: 96,
      titleHPadVp: 10,
      titleFontSizeVp: 14.5,
      titleHeightVp: 42,
      segmentSizePreset: 'mini',
      segmentMaxWidthVp: 0,
      segmentScrollable: false,
      textPillHPadVp: 10,
      textPillHeightVp: 36,
      barScrollable: true
    };
  }

  // 分支 2：未登录态（左：「动态」；右：仅自定义扩展按钮，无分段胶囊与发动态/切布局按钮）
  if (!input.loggedIn) {
    const tiers: Array<[number, number, number, number]> = [
      [baseBtn, baseGap, 15, 16],
      [Math.min(baseBtn, 36), Math.min(baseGap, 5), 12, 15.5],
      [34, 4, 10, 14.5]
    ];
    for (let i = 0; i < tiers.length; i++) {
      const btnSz: number = tiers[i][0];
      const gap: number = tiers[i][1];
      const titlePad: number = tiers[i][2];
      const titleFont: number = tiers[i][3];
      const titleW: number = estimateTwoCharTitlePillWidthVp(titleFont, titlePad, fontScale);
      const rightW: number = extraBtns > 0
        ? (extraBtns * btnSz + extraBtns * gap)
        : 0;
      if (titleW + rightW <= safeBudget) {
        return {
          btnSizeVp: btnSz,
          iconSizeVp: iconSizeForBtn(btnSz),
          gapVp: gap,
          titleMaxWidthVp: Math.max(86, titleW + 16),
          titleHPadVp: titlePad,
          titleFontSizeVp: titleFont,
          titleHeightVp: btnSz >= 38 ? 40 : (btnSz >= 36 ? 38 : 36),
          segmentSizePreset: baseSegPreset,
          segmentMaxWidthVp: 0,
          segmentScrollable: false,
          textPillHPadVp: 14,
          textPillHeightVp: 40,
          barScrollable: false
        };
      }
    }
    return {
      btnSizeVp: 34,
      iconSizeVp: iconSizeForBtn(34),
      gapVp: 4,
      titleMaxWidthVp: 66,
      titleHPadVp: 10,
      titleFontSizeVp: 14.5,
      titleHeightVp: 36,
      segmentSizePreset: 'mini',
      segmentMaxWidthVp: 0,
      segmentScrollable: false,
      textPillHPadVp: 12,
      textPillHeightVp: 36,
      barScrollable: true
    };
  }

  // 分支 3：已登录全部关注动态（核心主场景：左「动态」+ 右「全部|视频|专栏」+ 发动态 + 切布局 + extraBtns 自定义钮）
  const totalBtns: number = 2 + extraBtns;
  const candidates: DynTierCandidate[] = [
    // Tier 0：原版无损档（默认无扩展钮或宽屏直接命中）
    {
      btnSize: baseBtn,
      gap: baseGap,
      segPreset: baseSegPreset,
      titleHPad: 15,
      titleFont: 16,
      titleHeight: 40
    },
    // Tier 1：优先收紧分段条到 compact，保持 38vp 大按钮
    {
      btnSize: Math.min(baseBtn, 38),
      gap: Math.min(baseGap, 6),
      segPreset: narrowerPreset(baseSegPreset, 'compact'),
      titleHPad: 13,
      titleFont: 16,
      titleHeight: 38
    },
    // Tier 2：36vp 匀称按钮 + compact 分段（~400-420vp + 2 扩展钮）
    {
      btnSize: Math.min(baseBtn, 36),
      gap: Math.min(baseGap, 5),
      segPreset: narrowerPreset(baseSegPreset, 'compact'),
      titleHPad: 12,
      titleFont: 15.5,
      titleHeight: 38
    },
    // Tier 3：36vp 大触控圆钮 + mini 分段（391vp + 2 扩展钮完美一屏全显，且余量充裕）
    {
      btnSize: Math.min(baseBtn, 36),
      gap: Math.min(baseGap, 5),
      segPreset: 'mini',
      titleHPad: 12,
      titleFont: 15.5,
      titleHeight: 36
    },
    // Tier 4：34vp 紧凑圆钮 + mini 分段（大字体 / 360vp + 2 钮 / 391vp + 3 钮）
    {
      btnSize: 34,
      gap: Math.min(baseGap, 5),
      segPreset: 'mini',
      titleHPad: 11,
      titleFont: 15,
      titleHeight: 36
    },
    // Tier 5：极限无滚全显档（34vp + 4vp 间距 + 紧凑标题）
    {
      btnSize: 34,
      gap: 4,
      segPreset: 'mini',
      titleHPad: 10,
      titleFont: 14.5,
      titleHeight: 36
    }
  ];

  for (let i = 0; i < candidates.length; i++) {
    const c: DynTierCandidate = candidates[i];
    const titleW: number = estimateTwoCharTitlePillWidthVp(c.titleFont, c.titleHPad, fontScale);
    const segW: number = estimateDynFilterSegmentWidthVp(c.segPreset, fontScale);
    // 布局：[动态] -gap- [分段] -gap- [+] -gap- [布局] -gap- [extra...] => 共 (1 + totalBtns) 个 gap
    const totalUsed: number = titleW + segW + totalBtns * c.btnSize + (1 + totalBtns) * c.gap;
    if (totalUsed <= safeBudget) {
      return {
        btnSizeVp: c.btnSize,
        iconSizeVp: iconSizeForBtn(c.btnSize),
        gapVp: c.gap,
        titleMaxWidthVp: Math.max(titleW + 4, i === 0 ? (safeW < 360 ? 86 : 120) : titleW + 6),
        titleHPadVp: c.titleHPad,
        titleFontSizeVp: c.titleFont,
        titleHeightVp: c.titleHeight,
        segmentSizePreset: c.segPreset,
        segmentMaxWidthVp: 0,
        segmentScrollable: false,
        textPillHPadVp: 14,
        textPillHeightVp: 40,
        barScrollable: false
      };
    }
  }

  // Tier 6：全部按钮一屏完整显示，中间「全部|视频|专栏」分段胶囊自动限宽并启用胶囊内横滑
  const tightTitleW: number = estimateTwoCharTitlePillWidthVp(14.5, 10, fontScale);
  const remForSeg: number = Math.floor(safeBudget - tightTitleW - totalBtns * 34 - (1 + totalBtns) * 4);
  if (remForSeg >= DYN_MIN_SCROLL_SEGMENT_VP) {
    return {
      btnSizeVp: 34,
      iconSizeVp: iconSizeForBtn(34),
      gapVp: 4,
      titleMaxWidthVp: tightTitleW + 4,
      titleHPadVp: 10,
      titleFontSizeVp: 14.5,
      titleHeightVp: 36,
      segmentSizePreset: 'mini',
      segmentMaxWidthVp: remForSeg,
      segmentScrollable: true,
      textPillHPadVp: 12,
      textPillHeightVp: 36,
      barScrollable: false
    };
  }

  // Tier 7：极限窄屏/满配图标兜底——整条顶栏启用单层横向滑动（关闭分段内横滑杜绝嵌套滚动冲突）
  return {
    btnSizeVp: 34,
    iconSizeVp: iconSizeForBtn(34),
    gapVp: 4,
    titleMaxWidthVp: tightTitleW + 4,
    titleHPadVp: 10,
    titleFontSizeVp: 14.5,
    titleHeightVp: 36,
    segmentSizePreset: 'mini',
    segmentMaxWidthVp: 0,
    segmentScrollable: false,
    textPillHPadVp: 12,
    textPillHeightVp: 36,
    barScrollable: true
  };
}

/**
 * 求解「我的」页顶栏（`ShellTopBar.mineTopBar`）布局规格：
 * 消除旧版外层 Row(space:10) 对 Blank 与 6 个子项的多重间距浪费，防止自定义扩展多图标挤裁最右侧设置按钮。
 */
export function resolveMineTopBarLayout(input: MineTopBarLayoutInput): MineTopBarLayout {
  const safeW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const avail: number = safeAvailWidth(safeW, input.pagePadVp);
  const safeBudget: number = avail - BUDGET_SAFETY_MARGIN_VP;
  const extraBtns: number = Number.isFinite(input.extraBtnCount) && input.extraBtnCount > 0
    ? Math.floor(input.extraBtnCount)
    : 0;
  const fontScale: number = input.fontScale !== undefined && Number.isFinite(input.fontScale)
    ? input.fontScale
    : 1.0;

  // 右侧总圆钮数 = extraBtns + (消息铃铛 ? 1 : 0) + 设置(1)
  const totalBtns: number = extraBtns + (input.hasNativeMsg ? 1 : 0) + 1;
  // 右侧总项数 = totalBtns + 1 (「问小行」文字胶囊)
  // 布局：[我的] -gap- [extra...] -gap- [问小行] -gap- [消息?] -gap- [设置] => 共 (1 + totalBtns) 个 gap
  const baseBtn: number = (extraBtns >= 2 && safeW < 400) ? 36 : 40;
  const baseGap: number = extraBtns >= 2 ? 6 : (extraBtns === 1 ? 8 : 10);

  const candidates: MineTierCandidate[] = [
    {
      btnSize: baseBtn,
      gap: baseGap,
      titleHPad: 15,
      titleFont: 16,
      titleHeight: 40,
      xiaoxingHPad: 14,
      xiaoxingHeight: 40
    },
    {
      btnSize: Math.min(baseBtn, 38),
      gap: Math.min(baseGap, 6),
      titleHPad: 13,
      titleFont: 16,
      titleHeight: 38,
      xiaoxingHPad: 12,
      xiaoxingHeight: 38
    },
    {
      btnSize: Math.min(baseBtn, 36),
      gap: Math.min(baseGap, 5),
      titleHPad: 12,
      titleFont: 15.5,
      titleHeight: 36,
      xiaoxingHPad: 11,
      xiaoxingHeight: 36
    },
    {
      btnSize: 34,
      gap: 4,
      titleHPad: 10,
      titleFont: 14.5,
      titleHeight: 36,
      xiaoxingHPad: 10,
      xiaoxingHeight: 36
    }
  ];

  for (let i = 0; i < candidates.length; i++) {
    const c: MineTierCandidate = candidates[i];
    const titleW: number = estimateTwoCharTitlePillWidthVp(c.titleFont, c.titleHPad, fontScale);
    const xiaoxingW: number = estimateFloatingTextPillWidthVp(3, true, c.xiaoxingHPad, fontScale);
    const totalUsed: number = titleW + xiaoxingW + totalBtns * c.btnSize + (1 + totalBtns) * c.gap;
    if (totalUsed <= safeBudget) {
      return {
        btnSizeVp: c.btnSize,
        iconSizeVp: iconSizeForBtn(c.btnSize, true),
        gapVp: c.gap,
        titleMaxWidthVp: i === 0 ? 112 : Math.max(titleW + 6, 72),
        titleHPadVp: c.titleHPad,
        titleFontSizeVp: c.titleFont,
        titleHeightVp: c.titleHeight,
        xiaoxingHPadVp: c.xiaoxingHPad,
        xiaoxingHeightVp: c.xiaoxingHeight,
        barScrollable: false
      };
    }
  }

  return {
    btnSizeVp: 34,
    iconSizeVp: iconSizeForBtn(34, true),
    gapVp: 4,
    titleMaxWidthVp: 72,
    titleHPadVp: 10,
    titleFontSizeVp: 14.5,
    titleHeightVp: 36,
    xiaoxingHPadVp: 10,
    xiaoxingHeightVp: 36,
    barScrollable: true
  };
}

/**
 * 求解独立「听」页顶栏（`ShellTopBar.listenTopBar`）布局规格：
 * - 修复旧版外层 Row(space:10) + Blank(0) 多扣 12~14vp 及 138vp 硬保底导致多扩展图标裁切的问题；
 * - 兼容 4 项与 5 项（发现 / 歌单 / 听单 / 电台 / 来源）分段胶囊宽度预算与内横滑/整栏单层横滑互斥切换。
 */
export function resolveListenTopBarLayout(input: ListenTopBarLayoutInput): ListenTopBarLayout {
  const safeW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const avail: number = safeAvailWidth(safeW, input.pagePadVp);
  const mode: string = normalizeWidthMode(input.topBarWidth);
  const extraBtns: number = Number.isFinite(input.extraBtnCount) && input.extraBtnCount > 0
    ? Math.floor(input.extraBtnCount)
    : 0;
  const mdBp: number = Number.isFinite(input.mdBreakpointVp) && input.mdBreakpointVp > 0 ? input.mdBreakpointVp : 840;
  const rightBtns: number = 1 + (input.audioActive ? 1 : 0) + extraBtns;
  const tabs: number = input.tabCount !== undefined && Number.isFinite(input.tabCount) && input.tabCount >= 1
    ? Math.floor(input.tabCount)
    : 4;
  const isFiveOrMore: boolean = tabs >= 5;
  const shrinkThresholdVp: number = isFiveOrMore ? 156 : 138;
  const minScrollCapsuleVp: number = isFiveOrMore ? 108 : LISTEN_MIN_SCROLL_CAPSULE_VP;
  const fallbackScrollCapsuleVp: number = isFiveOrMore ? 192 : 160;

  let btnSize: number = 40;
  if (extraBtns >= 3 && safeW < 420) {
    btnSize = 34;
  } else if (mode === 'mini' || (extraBtns >= 2 && safeW < 395) || (extraBtns >= 1 && safeW < 370)) {
    btnSize = 36;
  } else if (mode === 'compact') {
    btnSize = 38;
  }
  let gap: number = extraBtns >= 3 && safeW < 420 ? 5 : (extraBtns >= 2 ? 6 : 8);

  // 布局：[分段胶囊] -gap- [btn1] -gap- [btn2] ... => 右侧按钮 + 全部间隙占用 rightBtns * (btnSize + gap)
  let remForCapsule: number = Math.floor(avail - rightBtns * (btnSize + gap));
  if (remForCapsule < shrinkThresholdVp) {
    btnSize = Math.min(btnSize, 34);
    gap = Math.min(gap, 5);
    remForCapsule = Math.floor(avail - rightBtns * (btnSize + gap));
  }
  if (remForCapsule < minScrollCapsuleVp) {
    gap = 4;
    remForCapsule = Math.floor(avail - rightBtns * (btnSize + gap));
  }

  let barScrollable: boolean = false;
  let capsuleAvail: number = remForCapsule;
  if (remForCapsule < minScrollCapsuleVp) {
    barScrollable = true;
    capsuleAvail = fallbackScrollCapsuleVp;
  }

  let desiredCap: number = isFiveOrMore ? 286 : 248;
  if (mode === 'fill') {
    desiredCap = safeW >= mdBp ? 680 : capsuleAvail;
  } else if (mode === 'compact') {
    desiredCap = isFiveOrMore ? 246 : 212;
  } else if (mode === 'mini') {
    desiredCap = isFiveOrMore ? 214 : 182;
  }
  const capsuleWidthVp: number = Math.min(capsuleAvail, desiredCap);
  const minEqualW: number = isFiveOrMore ? 222 : 176;
  const miniPresetThreshold: number = isFiveOrMore ? 240 : 194;
  const scrollable: boolean = !barScrollable && capsuleWidthVp < minEqualW;
  const equalWidth: boolean = !scrollable;
  const sizePreset: string = capsuleWidthVp < miniPresetThreshold ? 'mini' : mode;

  return {
    btnSizeVp: btnSize,
    iconSizeVp: iconSizeForBtn(btnSize),
    gapVp: gap,
    capsuleWidthVp: capsuleWidthVp,
    scrollable: scrollable,
    equalWidth: equalWidth,
    sizePreset: sizePreset,
    barScrollable: barScrollable
  };
}
