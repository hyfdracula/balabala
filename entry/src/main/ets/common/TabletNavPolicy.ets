import {
  DOCK_BOTTOM_OFFSET_DEFAULT,
  dockOrbItemId,
  isDockOrbToken,
  isDockPrimaryId,
  isDockValidItemId,
  parseDockKeyList,
  resolveDockContentReserveVp
} from './DockConfig';

/**
 * 平板 / 大屏导航栏形态纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 秒级单测）：
 * - 默认 `'bottom'`：全端保持底部悬浮液态玻璃导航栏，绝不在平板/宽屏强制显示左侧边栏；
 * - 可选 `'side_left'` / `'side_right'`：仅在宽屏视口（>= 600vp，平板 / 2in1 / 折叠屏展开态）生效，
 *   以悬浮可收起竖向胶囊呈现，支持一键点击收起/展开与向外轻滑收起，窄屏自动回退底栏；
 * - 同步收口主壳内容区底部留白、侧栏纵向高度避让（防压顶栏/底手势条）与滑动手势判定。
 */
export type TabletNavMode = 'bottom' | 'side_left' | 'side_right';

export const TABLET_NAV_MODE_BOTTOM: TabletNavMode = 'bottom';
export const TABLET_NAV_MODE_SIDE_LEFT: TabletNavMode = 'side_left';
export const TABLET_NAV_MODE_SIDE_RIGHT: TabletNavMode = 'side_right';
export const TABLET_NAV_MODE_DEFAULT: TabletNavMode = TABLET_NAV_MODE_BOTTOM;

/** 与 BREAKPOINT_SM_END (600vp) 对齐：低于 600vp 的直板手机/外屏/窄分屏强制回退底部悬浮栏 */
export const TABLET_NAV_MIN_WIDTH_VP: number = 600;

export const TABLET_SIDE_RAIL_WIDTH_VP: number = 60;
export const TABLET_SIDE_RAIL_COMPACT_WIDTH_VP: number = 52;
export const TABLET_SIDE_RAIL_EDGE_MARGIN_VP: number = 10;
export const TABLET_SIDE_RAIL_COLLAPSED_WIDTH_VP: number = 28;
export const TABLET_SIDE_RAIL_COLLAPSED_HEIGHT_VP: number = 64;
export const TABLET_SIDE_RAIL_COLLAPSE_SWIPE_VP: number = 28;
export const TABLET_SIDE_RAIL_EXPAND_SWIPE_VP: number = 20;

export interface SideRailMetrics {
  railWidthVp: number;
  itemHeightVp: number;
  iconSizeVp: number;
  labelFontSizeVp: number;
  showLabels: boolean;
  toggleBtnHeightVp: number;
  containerHeightVp: number;
  scrollable: boolean;
  topSafeClearanceVp: number;
  bottomSafeClearanceVp: number;
}

export function normalizeTabletNavMode(raw: string): TabletNavMode {
  if (raw === TABLET_NAV_MODE_SIDE_LEFT) {
    return TABLET_NAV_MODE_SIDE_LEFT;
  }
  if (raw === TABLET_NAV_MODE_SIDE_RIGHT) {
    return TABLET_NAV_MODE_SIDE_RIGHT;
  }
  return TABLET_NAV_MODE_BOTTOM;
}

export function isWideViewportForTabletNav(winWidthVp: number): boolean {
  return Number.isFinite(winWidthVp) && winWidthVp >= TABLET_NAV_MIN_WIDTH_VP;
}

/**
 * 解析当前窗口实际生效的主壳导航形态：
 * - 非宽屏（< 600vp）恒定返回 `'bottom'`，不影响直板手机、折叠外屏与窄分屏；
 * - 宽屏下默认返回 `'bottom'`，绝不强制弹出左侧边栏，仅在用户主动选择时激活可收起左/右侧悬浮栏。
 */
export function resolveEffectiveShellNavMode(savedMode: string, winWidthVp: number): TabletNavMode {
  const norm: TabletNavMode = normalizeTabletNavMode(savedMode);
  if (norm === TABLET_NAV_MODE_BOTTOM) {
    return TABLET_NAV_MODE_BOTTOM;
  }
  return isWideViewportForTabletNav(winWidthVp) ? norm : TABLET_NAV_MODE_BOTTOM;
}

export function isShellSideRailActive(savedMode: string, winWidthVp: number): boolean {
  return resolveEffectiveShellNavMode(savedMode, winWidthVp) !== TABLET_NAV_MODE_BOTTOM;
}

/**
 * 解析侧边悬浮栏条目序列（按顺序收集主胶囊与独立圆钮，去重并保证至少保留 1 个主 Tab 防死锁）：
 * - 非自定义模式：严格对齐默认主 Tab（首页/动态/[听]/我的）+ 可选竖屏连刷 + 搜索；
 * - 自定义模式：按 `dockBottomSlotsKey` 与 `dockCapsuleItemsKey` 的真实槽位顺序平铺展开，零遗漏且不重复。
 */
export function resolveSideRailItems(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  dockBottomSlotsKey: string,
  listenEntryOn: boolean,
  storyEntryOn: boolean
): string[] {
  const out: string[] = [];
  const pushUnique = (id: string): void => {
    if (isDockValidItemId(id) && out.indexOf(id) < 0) {
      out.push(id);
    }
  };

  if (!dockCustomOn) {
    pushUnique('home');
    pushUnique('dynamic');
    if (listenEntryOn) {
      pushUnique('listen');
    }
    pushUnique('mine');
    if (storyEntryOn) {
      pushUnique('story');
    }
    pushUnique('search');
    return out;
  }

  const capItems: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const bottomSlots: string[] = parseDockKeyList(dockBottomSlotsKey);
  for (let i = 0; i < bottomSlots.length; i++) {
    const tok: string = bottomSlots[i];
    if (tok === 'capsule') {
      for (let j = 0; j < capItems.length; j++) {
        pushUnique(capItems[j]);
      }
    } else if (isDockOrbToken(tok)) {
      pushUnique(dockOrbItemId(tok));
    }
  }
  if (out.length === 0) {
    for (let j = 0; j < capItems.length; j++) {
      pushUnique(capItems[j]);
    }
  }
  let hasPrimary: boolean = false;
  for (let i = 0; i < out.length; i++) {
    if (isDockPrimaryId(out[i])) {
      hasPrimary = true;
      break;
    }
  }
  if (!hasPrimary) {
    out.unshift('home');
  }
  return out;
}

/**
 * 计算可收起侧边悬浮栏尺寸几何：
 * - 严格避让顶部悬浮顶栏（`topInset + 66`）与底部系统手势条（`bottomInset + 22`）；
 * - 矮屏（如横屏分屏或小平板）自动收紧行高或切换仅图标模式并在超出可用高度时启用内部滚动，绝不越界裁切。
 */
export function resolveSideRailMetrics(
  winHeightVp: number,
  itemCount: number,
  preferIconOnly: boolean,
  topInset: number,
  bottomInset: number
): SideRailMetrics {
  const safeH: number = Number.isFinite(winHeightVp) && winHeightVp > 200 ? winHeightVp : 760;
  const safeTop: number = Number.isFinite(topInset) && topInset >= 0 ? topInset : 36;
  const safeBottom: number = Number.isFinite(bottomInset) && bottomInset >= 0 ? bottomInset : 20;
  const count: number = Math.max(1, Math.floor(itemCount));

  const topSafeClearanceVp: number = safeTop + 66;
  const bottomSafeClearanceVp: number = safeBottom + 22;
  const maxAvailH: number = Math.max(180, Math.floor(safeH - topSafeClearanceVp - bottomSafeClearanceVp));

  const padY: number = 14;
  const itemGap: number = 4;
  const toggleBtnHeightVp: number = 34;
  const dividerHeightVp: number = 9;
  const chromeH: number = padY + toggleBtnHeightVp + dividerHeightVp;

  const fullItemH: number = 50;
  const compactItemH: number = 42;
  const fullNeededH: number = chromeH + count * fullItemH + Math.max(0, count - 1) * itemGap;
  const compactNeededH: number = chromeH + count * compactItemH + Math.max(0, count - 1) * itemGap;

  let showLabels: boolean = !preferIconOnly;
  let itemHeightVp: number = showLabels ? fullItemH : compactItemH;
  if (showLabels && fullNeededH > maxAvailH && compactNeededH <= maxAvailH) {
    showLabels = false;
    itemHeightVp = compactItemH;
  } else if (showLabels && fullNeededH > maxAvailH) {
    itemHeightVp = 46;
  }

  const naturalH: number = chromeH + count * itemHeightVp + Math.max(0, count - 1) * itemGap;
  const scrollable: boolean = naturalH > maxAvailH;
  const containerHeightVp: number = scrollable ? maxAvailH : naturalH;

  return {
    railWidthVp: showLabels ? TABLET_SIDE_RAIL_WIDTH_VP : TABLET_SIDE_RAIL_COMPACT_WIDTH_VP,
    itemHeightVp: itemHeightVp,
    iconSizeVp: showLabels ? 20 : 21,
    labelFontSizeVp: 9.5,
    showLabels: showLabels,
    toggleBtnHeightVp: toggleBtnHeightVp,
    containerHeightVp: containerHeightVp,
    scrollable: scrollable,
    topSafeClearanceVp: topSafeClearanceVp,
    bottomSafeClearanceVp: bottomSafeClearanceVp
  };
}

/** 侧边悬浮栏激活时底部已无悬浮底栏，收紧内容区底部留白以释放可视高度 */
export function resolveSideRailContentBottomReserveVp(bottomInset: number, extraVp: number = 0): number {
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  const safeExtra: number = Number.isFinite(extraVp) ? Math.max(0, extraVp) : 0;
  return Math.max(20, safeInset + 16 + safeExtra);
}

/**
 * 统一计算主壳内容区底部留白：
 * - 当侧边悬浮栏生效时，底部已无悬浮底栏占位，立即释放约 70~90vp 底部可视空间；
 * - 当底部悬浮栏生效（默认或窄屏自动回退）时，100% 沿用 `resolveDockContentReserveVp` 原算法零回归。
 */
export function resolveShellContentBottomReserveVp(
  tabletNavMode: string,
  winWidthVp: number,
  bottomInset: number,
  baseReserveVp: number,
  extraVp: number = 0,
  dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT,
  compactViewport: boolean = false
): number {
  if (isShellSideRailActive(tabletNavMode, winWidthVp)) {
    return resolveSideRailContentBottomReserveVp(bottomInset, extraVp);
  }
  return resolveDockContentReserveVp(bottomInset, baseReserveVp, extraVp, dockBottomOffsetVp, compactViewport);
}

/** 判定侧边悬浮栏向外轻滑是否应触发收起（左侧栏左滑收起，右侧栏右滑收起，且要求横向主导防误触） */
export function shouldCollapseSideRailOnSwipe(side: TabletNavMode, offsetX: number, offsetY: number): boolean {
  if (!Number.isFinite(offsetX) || !Number.isFinite(offsetY)) {
    return false;
  }
  if (Math.abs(offsetX) < Math.abs(offsetY) * 1.2) {
    return false;
  }
  if (side === TABLET_NAV_MODE_SIDE_LEFT) {
    return offsetX <= -TABLET_SIDE_RAIL_COLLAPSE_SWIPE_VP;
  }
  if (side === TABLET_NAV_MODE_SIDE_RIGHT) {
    return offsetX >= TABLET_SIDE_RAIL_COLLAPSE_SWIPE_VP;
  }
  return false;
}

/** 判定收起态边缘拉手向内轻滑是否应触发重新展开 */
export function shouldExpandSideRailOnSwipe(side: TabletNavMode, offsetX: number, offsetY: number): boolean {
  if (!Number.isFinite(offsetX) || !Number.isFinite(offsetY)) {
    return false;
  }
  if (Math.abs(offsetX) < Math.abs(offsetY) * 1.15) {
    return false;
  }
  if (side === TABLET_NAV_MODE_SIDE_LEFT) {
    return offsetX >= TABLET_SIDE_RAIL_EXPAND_SWIPE_VP;
  }
  if (side === TABLET_NAV_MODE_SIDE_RIGHT) {
    return offsetX <= -TABLET_SIDE_RAIL_EXPAND_SWIPE_VP;
  }
  return false;
}

export function tabletNavModeLabel(mode: string): string {
  const m: TabletNavMode = normalizeTabletNavMode(mode);
  if (m === TABLET_NAV_MODE_SIDE_LEFT) {
    return '左侧悬浮栏（可收起）';
  }
  if (m === TABLET_NAV_MODE_SIDE_RIGHT) {
    return '右侧悬浮栏（可收起）';
  }
  return '底部悬浮栏（默认）';
}

export function tabletNavModeShortLabel(mode: string): string {
  const m: TabletNavMode = normalizeTabletNavMode(mode);
  if (m === TABLET_NAV_MODE_SIDE_LEFT) {
    return '可收起左栏';
  }
  if (m === TABLET_NAV_MODE_SIDE_RIGHT) {
    return '可收起右栏';
  }
  return '底部悬浮';
}

export function tabletNavModeDesc(mode: string): string {
  const m: TabletNavMode = normalizeTabletNavMode(mode);
  if (m === TABLET_NAV_MODE_SIDE_LEFT) {
    return '宽屏/平板在左侧展示悬浮液态玻璃侧栏，支持一键点击或左滑收起，不强制占屏';
  }
  if (m === TABLET_NAV_MODE_SIDE_RIGHT) {
    return '宽屏/平板在右侧展示悬浮液态玻璃侧栏，顺手贴合右手操作，支持一键或右滑收起';
  }
  return '全端统一使用底部悬浮导航栏，绝不在平板端强制显示左侧边栏（默认）';
}

export function tabletNavModeToast(mode: string): string {
  const m: TabletNavMode = normalizeTabletNavMode(mode);
  if (m === TABLET_NAV_MODE_SIDE_LEFT) {
    return '已切换平板/大屏为「可收起左侧悬浮栏」（宽屏生效，点箭头或左滑随时收起）';
  }
  if (m === TABLET_NAV_MODE_SIDE_RIGHT) {
    return '已切换平板/大屏为「可收起右侧悬浮栏」（宽屏生效，点箭头或右滑随时收起）';
  }
  return '已恢复平板/大屏「底部悬浮栏」（不强制显示侧边栏）';
}
