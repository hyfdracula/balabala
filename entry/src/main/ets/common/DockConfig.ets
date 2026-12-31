import {
  DOCK_DYNAMIC_BADGE_DEFAULT,
  normalizeDockDynamicBadgeMode
} from './DynamicUnreadPolicy';

export const DOCK_CUSTOM_VERSION_CURRENT: number = 2;

export const DOCK_PRIMARY_IDS: string[] = ['home', 'dynamic', 'listen', 'mine'];
export const DOCK_ACTION_IDS: string[] = [
  'search',
  'story',
  'history',
  'watch_later',
  'fav',
  'bangumi',
  'cache',
  'message',
  'settings'
];
export const DOCK_ALL_ITEM_IDS: string[] = [
  'home',
  'dynamic',
  'listen',
  'mine',
  'search',
  'story',
  'history',
  'watch_later',
  'fav',
  'bangumi',
  'cache',
  'message',
  'settings'
];
export const DOCK_ALL_CAPSULE_IDS: string[] = DOCK_ALL_ITEM_IDS;
export const DOCK_ALL_SLOT_IDS: string[] = ['capsule', 'story', 'search'];

export const DOCK_SEARCH_POS_DEFAULT: string = 'dock_orb';
export const DOCK_STORY_POS_DEFAULT: string = 'hidden';
export const DOCK_ALIGN_DEFAULT: string = 'center';
export const DOCK_WIDTH_DEFAULT: string = 'auto';
export const DOCK_ACTIVE_BG_DEFAULT: boolean = true;
export const DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT: boolean = false;
export const DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT: boolean = false;
/** HarmonyOS 6.1+ 官方悬浮式底部页签标准高度（vp），「跟随系统高度」开启后底栏高度与之对齐 */
export const DOCK_SYSTEM_DEFAULT_HEIGHT_VP: number = 56;
export const DOCK_BASE_HEIGHT_NORMAL_VP: number = 58;
export const DOCK_BASE_HEIGHT_COMPACT_VP: number = 50;
export const DOCK_BOTTOM_OFFSET_DEFAULT: number = 0;
export const DOCK_BOTTOM_OFFSET_MIN: number = -28;
export const DOCK_BOTTOM_OFFSET_MAX: number = 24;
export const DOCK_BOTTOM_MARGIN_MIN_VP: number = 4;
export const DOCK_LABEL_MODE_DEFAULT: string = 'icon_text';
export const DOCK_LABEL_MODE_ICON_ONLY: string = 'icon_only';
/** 底部导航栏常驻显示默认关闭：默认保持「上滑自动隐藏、下滑恢复」既有交互 */
export const DOCK_ALWAYS_SHOW_DEFAULT: boolean = false;
/** 底部导航栏滚动自动隐藏默认开启（与 1.8.17 起的默认体验保持一致） */
export const DOCK_AUTO_HIDE_DEFAULT: boolean = true;

export interface DockBottomOffsetPreset {
  id: string;
  label: string;
  offsetVp: number;
  desc: string;
}

export const DOCK_BOTTOM_OFFSET_PRESETS: DockBottomOffsetPreset[] = [
  { id: 'snug', label: '贴底', offsetVp: -24, desc: '紧贴手势条上方，释放更多底部画面' },
  { id: 'low', label: '偏低', offsetVp: -16, desc: '适当下移，贴近主流悬浮底栏位置' },
  { id: 'slight', label: '微降', offsetVp: -8, desc: '轻度下沉，兼顾视觉比例与防误触' },
  { id: 'default', label: '默认', offsetVp: 0, desc: '保留原版默认位置与底部安全区间距' },
  { id: 'high', label: '抬高', offsetVp: 12, desc: '适当上移，厚手机壳或单手握持更好点按' }
];

export const DEFAULT_DOCK_CAPSULE_ITEMS: string[] = ['home', 'dynamic', 'listen', 'mine'];
export const DEFAULT_DOCK_SLOT_ORDER: string[] = ['capsule', 'story', 'search'];
export const DEFAULT_DOCK_BOTTOM_SLOTS: string[] = ['capsule', 'orb:search'];
export const DEFAULT_DOCK_TOP_ITEMS: string[] = [];

export const DOCK_MAX_CAPSULE_ITEMS: number = 6;
export const DOCK_MAX_BOTTOM_ORBS: number = 4;
export const DOCK_MAX_BOTTOM_ORBS_NO_CAPSULE: number = 5;
export const DOCK_MAX_BOTTOM_TOTAL_ITEMS: number = 7;
export const DOCK_MAX_SPACERS: number = 2;
export const DOCK_MAX_TOP_ITEMS: number = 3;

export interface DockItemMeta {
  id: string;
  label: string;
  title: string;
  desc: string;
  category: string; // 'primary' | 'action'
  accentOrb: boolean;
}

export const DOCK_ITEM_CATALOG: DockItemMeta[] = [
  { id: 'home', label: '首页', title: '首页', desc: '推荐、热门、番剧、排行与直播', category: 'primary', accentOrb: false },
  { id: 'dynamic', label: '动态', title: '动态', desc: '关注 UP 主最新动态与专栏', category: 'primary', accentOrb: false },
  { id: 'listen', label: '听', title: '听', desc: '独立音频空间与歌单连播', category: 'primary', accentOrb: false },
  { id: 'mine', label: '我的', title: '我的', desc: '个人中心、收藏与设置入口', category: 'primary', accentOrb: false },
  { id: 'search', label: '搜索', title: '搜索', desc: '全局搜索视频、番剧与 UP 主', category: 'action', accentOrb: false },
  { id: 'story', label: '连刷', title: '竖屏连刷', desc: 'Story 竖屏沉浸短视频流', category: 'action', accentOrb: false },
  { id: 'history', label: '历史', title: '观看历史', desc: '观看记录与本地断点续播', category: 'action', accentOrb: false },
  { id: 'watch_later', label: '稍后', title: '稍后再看', desc: '稍后再看待播视频队列', category: 'action', accentOrb: false },
  { id: 'fav', label: '收藏', title: '我的收藏', desc: '收藏夹与订阅合集管理', category: 'action', accentOrb: false },
  { id: 'bangumi', label: '追番', title: '追番影视', desc: '我的追番、国创与影视追剧', category: 'action', accentOrb: false },
  { id: 'cache', label: '缓存', title: '离线缓存', desc: '已下载视频与离线播放管理', category: 'action', accentOrb: false },
  { id: 'message', label: '消息', title: '消息中心', desc: '回复、私信、@ 与系统通知', category: 'action', accentOrb: false },
  { id: 'settings', label: '设置', title: '设置', desc: '直达应用设置与个性化配置', category: 'action', accentOrb: false }
];

export interface DockCustomSnapshot {
  dockCustomOn: boolean;
  dockSearchPos: string;
  dockStoryPos: string;
  dockBarAlign: string;
  dockCapsuleItems: string[];
  dockSlotOrder: string[];
  dockCustomSmartGrip: boolean;
  dockCustomVersion: number;
  dockBottomSlots: string[];
  dockTopItems: string[];
  dockLabelMode: string;
}

export interface NormalizedDockLayout {
  capsuleItems: string[];
  bottomSlots: string[];
  topItems: string[];
  labelMode: string;
  barAlign: string;
  searchPos: string;
  storyPos: string;
  slotOrder: string[];
}

export function isDockPrimaryId(id: string): boolean {
  return id === 'home' || id === 'dynamic' || id === 'listen' || id === 'mine';
}

export function isDockValidItemId(id: string): boolean {
  return DOCK_ALL_ITEM_IDS.indexOf(id) >= 0;
}

export function isDockOrbToken(token: string): boolean {
  return token.startsWith('orb:') && isDockValidItemId(token.substring(4));
}

export function dockOrbItemId(token: string): string {
  return isDockOrbToken(token) ? token.substring(4) : '';
}

export function makeDockOrbToken(itemId: string): string {
  return 'orb:' + itemId;
}

export function isDockSpacerToken(token: string): boolean {
  return token === 'spacer' || token.startsWith('spacer:');
}

export function allocateSpacerToken(slots: string[]): string {
  for (let n = 1; n <= DOCK_MAX_SPACERS + 4; n++) {
    const candidate: string = 'spacer:' + String(n);
    if (slots.indexOf(candidate) < 0) {
      return candidate;
    }
  }
  return 'spacer:' + String(Date.now());
}

export function normalizeDockSearchPos(raw: string): string {
  if (raw === 'dock_orb' || raw === 'top_bar' || raw === 'both' || raw === 'dock_tab' || raw === 'hidden') {
    return raw;
  }
  return DOCK_SEARCH_POS_DEFAULT;
}

export function normalizeDockStoryPos(raw: string): string {
  if (raw === 'hidden' || raw === 'dock_orb' || raw === 'dock_tab') {
    return raw;
  }
  return DOCK_STORY_POS_DEFAULT;
}

export function normalizeDockBarAlign(raw: string): string {
  if (raw === 'center' || raw === 'right' || raw === 'left' || raw === 'split') {
    return raw;
  }
  return DOCK_ALIGN_DEFAULT;
}

export function normalizeDockLabelMode(raw: string): string {
  if (raw === DOCK_LABEL_MODE_ICON_ONLY) {
    return DOCK_LABEL_MODE_ICON_ONLY;
  }
  return DOCK_LABEL_MODE_DEFAULT;
}

export function normalizeDockWidth(raw: string): string {
  if (raw === 'auto' || raw === 'standard' || raw === 'compact' || raw === 'mini') {
    return raw;
  }
  return DOCK_WIDTH_DEFAULT;
}

/** 判定底栏当前项是否渲染选中态主题色柔和底色遮罩（默认开启，关闭后仅保留实心图标与主题色高亮） */
export function shouldShowDockActiveBg(active: boolean, dockActiveBg: boolean): boolean {
  return active && dockActiveBg;
}

/**
 * 判定导航项图标是否应使用主题高亮色（选中态专属语义）：
 * 仅当前真正处于选中态（active === true）时返回 true；
 * 所有未选中的主标签与动作入口（含「连刷」story）统一保持中性前景色，避免未选中时呈现选中态红/粉高亮。
 */
export function shouldAccentDockItemIcon(id: string, active: boolean): boolean {
  return isDockValidItemId(id) && active;
}

export const DOCK_EFFECTIVE_SCALE_MIN: number = 0.5;
export const DOCK_EFFECTIVE_SCALE_MAX: number = 2.0;

/** 归一化当前窗口生效界面缩放倍率（systemDensity/defaultDensity 或自定义 uiScale），异常值回退 1.0 */
export function normalizeDockEffectiveScale(rawScale: number): number {
  if (!Number.isFinite(rawScale) || rawScale <= 0.01) {
    return 1.0;
  }
  const clamped: number = Math.max(DOCK_EFFECTIVE_SCALE_MIN, Math.min(DOCK_EFFECTIVE_SCALE_MAX, rawScale));
  return Math.round(clamped * 1000) / 1000;
}

/**
 * 解析底栏布局档位判定所用的参考视口宽度（vp）：
 * - 关闭「底栏完全跟随系统界面缩放」（默认）时沿用实时逻辑宽 winWidthVp，100% 保持原版紧凑阈值；
 * - 开启后按 `winWidthVp * effectiveUiScale` 还原基准密度下的物理等效宽度，
 *   避免调大系统界面缩放导致逻辑宽跌破 360/370vp 后误触紧凑缩小（反抵消系统缩放），
 *   也避免调小系统界面缩放跨越 360/600vp 阈值时底栏反而反向变大。
 */
export function resolveDockScaleRefWidthVp(
  winWidthVp: number,
  effectiveUiScale: number = 1.0,
  followSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT
): number {
  const safeW: number = Number.isFinite(winWidthVp) && winWidthVp > 100 ? winWidthVp : 390;
  if (!followSystemScale) {
    return safeW;
  }
  return safeW * normalizeDockEffectiveScale(effectiveUiScale);
}

/** 解析底栏紧凑视口判定所用的参考视口高度（vp） */
export function resolveDockScaleRefHeightVp(
  winHeightVp: number,
  effectiveUiScale: number = 1.0,
  followSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT
): number {
  const safeH: number = Number.isFinite(winHeightVp) && winHeightVp > 100 ? winHeightVp : 844;
  if (!followSystemScale) {
    return safeH;
  }
  return safeH * normalizeDockEffectiveScale(effectiveUiScale);
}

/**
 * 判定底栏是否进入紧凑形态（50vp 高度 / +4vp 距底 / 缩小图标与字号）：
 * - 关闭「底栏完全跟随系统界面缩放」时等价于原版 `winWidthVp < 360 || winHeightVp < 460`；
 * - 开启后以基准密度等效视口尺寸判定：直板手机调大系统界面缩放不再误降为 50vp 紧凑态，
 *   真实小屏外屏（如 326x326vp 折叠外屏）在各缩放档位下也保持稳定等比缩放不跳档。
 */
export function resolveDockCompactViewport(
  winWidthVp: number,
  winHeightVp: number,
  effectiveUiScale: number = 1.0,
  followSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT
): boolean {
  const refW: number = resolveDockScaleRefWidthVp(winWidthVp, effectiveUiScale, followSystemScale);
  const refH: number = resolveDockScaleRefHeightVp(winHeightVp, effectiveUiScale, followSystemScale);
  return (refW > 100 && refW < 360) || (refH > 100 && refH < 460);
}

export interface DockGeometryInput {
  winWidthVp: number;
  winHeightVp: number;
  bottomInset: number;
  pagePadVp: number;
  dockWidth: string;
  dockLayout: string;
  dockCustomOn: boolean;
  listenEntryOn: boolean;
  storyEntryOn: boolean;
  dockBottomOffsetVp: number;
  effectiveUiScale: number;
  dockFollowSystemScale: boolean;
  dockFollowSystemHeight?: boolean;
  customCapsuleCount: number;
  customOrbCount: number;
  customHasCapsule: boolean;
  customSpacerCount: number;
  customAlign: string;
  hideCapsuleLabel: boolean;
}

export interface DockGeometryMetrics {
  compactViewport: boolean;
  gapVp: number;
  orbSizeVp: number;
  capsuleWidthVp: number;
  bottomMarginVp: number;
  collapseTranslateYVp: number;
  tabIconFontSize: number;
  tabLabelFontSize: number;
  tabItemSpaceVp: number;
  searchOrbIconSize: number;
  storyOrbIconSize: number;
}

const DOCK_SM_BREAKPOINT_VP: number = 600;

/**
 * 解析底栏基础高度/圆钮直径（vp）：
 * - 默认关闭「跟随系统高度」时严格保持原版 58vp（常规）与 50vp（紧凑/迷你档）零回归；
 * - 开启后统一对齐 HarmonyOS 悬浮式底部页签标准高度 56vp，不再随紧凑档或迷你档降为 50vp。
 */
export function resolveDockBaseOrbSizeVp(
  dockWidth: string,
  compactViewport: boolean,
  followSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT
): number {
  if (followSystemHeight === true) {
    return DOCK_SYSTEM_DEFAULT_HEIGHT_VP;
  }
  return (dockWidth === 'mini' || compactViewport) ? DOCK_BASE_HEIGHT_COMPACT_VP : DOCK_BASE_HEIGHT_NORMAL_VP;
}

/**
 * 统一底栏几何尺寸纯逻辑计算引擎（ShellPage 主底栏、AudioMiniBar 与单测单一真相源）：
 * - `dockFollowSystemScale = false`：与原版 ShellPage 每一项尺寸、断点与边距保持逐像素等价（零回归）；
 * - `dockFollowSystemScale = true`：所有档位阈值（<360 / <370 / <400 / >=600）均按基准密度等效尺寸评估，
 *   确保底栏高度（58vp）、胶囊宽度、距底间距（bottomInset + 10）、图标与文字严格按系统界面缩放 1:1 变化，
 *   同时保留基于实时逻辑宽 `winWidthVp` 的防越界硬保护上限，杜绝极高缩放或密集自定义槽位溢出屏幕边缘。
 */
export function resolveDockGeometry(input: DockGeometryInput): DockGeometryMetrics {
  const winW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const winH: number = Number.isFinite(input.winHeightVp) && input.winHeightVp > 100 ? input.winHeightVp : 844;
  const followSys: boolean = input.dockFollowSystemScale === true;
  const followSysHeight: boolean = input.dockFollowSystemHeight === true;
  const effScale: number = normalizeDockEffectiveScale(input.effectiveUiScale);
  const refW: number = resolveDockScaleRefWidthVp(winW, effScale, followSys);
  const compactViewport: boolean = resolveDockCompactViewport(winW, winH, effScale, followSys);
  const dockWidth: string = normalizeDockWidth(input.dockWidth);
  const pagePad: number = Number.isFinite(input.pagePadVp) && input.pagePadVp > 0 ? input.pagePadVp : 14;
  const iconOnly: boolean = dockWidth === 'mini' || input.hideCapsuleLabel;

  // 1. 浮岛间距
  let gapVp: number = compactViewport ? 8 : 10;
  if (input.dockCustomOn) {
    const islandCount: number = (input.customHasCapsule ? 1 : 0) + Math.max(0, input.customOrbCount);
    const gapCheckW: number = followSys ? refW : winW;
    if (islandCount >= 4 && gapCheckW < 430) {
      gapVp = 6;
    } else if (islandCount >= 3 && gapCheckW < 380) {
      gapVp = 7;
    }
  }

  // 2. 底栏高度 / 圆钮直径
  const baseOrb: number = resolveDockBaseOrbSizeVp(dockWidth, compactViewport, followSysHeight);
  let orbSizeVp: number = baseOrb;
  if (!input.dockCustomOn) {
    if (followSys || followSysHeight) {
      const sidePadDef: number = input.dockLayout === 'split' ? pagePad : 12;
      const orbCountDef: number = input.storyEntryOn ? 2 : 1;
      const minSafeCapDef: number = input.listenEntryOn ? 128 : 104;
      const orbBudgetRaw: number = winW - sidePadDef * 2 - minSafeCapDef - orbCountDef * gapVp;
      if (orbCountDef * baseOrb > orbBudgetRaw) {
        orbSizeVp = Math.max(44, Math.min(baseOrb, Math.floor(orbBudgetRaw / orbCountDef)));
      }
    }
  } else {
    const orbCount: number = Math.max(0, input.customOrbCount);
    const hasCap: boolean = input.customHasCapsule;
    const capCount: number = hasCap ? Math.max(1, input.customCapsuleCount) : 0;
    const islandCount: number = (hasCap ? 1 : 0) + orbCount;
    if (orbCount > 0) {
      const hasSp: boolean = input.customSpacerCount > 0;
      const sidePad: number = (hasSp || input.customAlign !== 'center') ? pagePad : 12;
      const availW: number = Math.max(200, Math.floor(winW - sidePad * 2));
      const minCapW: number = hasCap ? (capCount * (iconOnly ? 38 : 44) + 10) : 0;
      const needed: number = orbCount * baseOrb + minCapW + Math.max(0, islandCount - 1) * gapVp;
      const orbTierW: number = followSys ? refW : winW;
      if (needed > availW) {
        const orbBudget: number = availW - minCapW - Math.max(0, islandCount - 1) * gapVp;
        orbSizeVp = Math.max(44, Math.min(baseOrb, Math.floor(orbBudget / orbCount)));
      } else if (orbCount >= 3 && orbTierW < 400) {
        orbSizeVp = Math.min(baseOrb, 50);
      }
    }
  }

  // 3. 主胶囊宽度
  let capsuleWidthVp: number;
  if (!input.dockCustomOn) {
    const fourTabs: boolean = input.listenEntryOn;
    const tierW: number = followSys ? refW : winW;
    let desired: number;
    if (dockWidth === 'standard') {
      desired = fourTabs ? 276 : 248;
    } else if (dockWidth === 'compact') {
      desired = fourTabs ? 240 : 212;
    } else if (dockWidth === 'mini') {
      desired = fourTabs ? 212 : 182;
    } else {
      const base: number = fourTabs
        ? (input.storyEntryOn ? 236 : 268)
        : (input.storyEntryOn ? 204 : 236);
      if (tierW >= DOCK_SM_BREAKPOINT_VP) {
        desired = fourTabs
          ? (input.storyEntryOn ? 260 : 292)
          : (input.storyEntryOn ? 220 : 256);
      } else {
        desired = tierW < 370 ? base - 16 : base;
      }
    }
    const sidePad: number = input.dockLayout === 'split' ? pagePad : 12;
    const orbCount: number = input.storyEntryOn ? 2 : 1;
    const availRaw: number = Math.floor(winW - sidePad * 2 - orbCount * orbSizeVp - orbCount * gapVp);
    const maxAvail: number = followSys
      ? Math.max(Math.min(150, Math.max(96, availRaw)), availRaw)
      : Math.max(150, availRaw);
    capsuleWidthVp = Math.min(desired, maxAvail);
  } else {
    const count: number = Math.max(1, input.customCapsuleCount);
    const orbCount: number = Math.max(0, input.customOrbCount);
    const spCount: number = Math.max(0, input.customSpacerCount);
    const tierW: number = followSys ? refW : winW;
    let perTab: number;
    if (iconOnly) {
      if (dockWidth === 'standard') {
        perTab = count >= 5 ? 48 : 54;
      } else if (dockWidth === 'compact') {
        perTab = count >= 5 ? 44 : 48;
      } else if (dockWidth === 'mini') {
        perTab = 42;
      } else {
        perTab = tierW >= DOCK_SM_BREAKPOINT_VP ? 54 : (orbCount >= 2 ? 44 : (count >= 5 ? 46 : 50));
      }
    } else if (dockWidth === 'standard') {
      perTab = count >= 6 ? 54 : (count >= 5 ? 60 : 70);
    } else if (dockWidth === 'compact') {
      perTab = count >= 6 ? 48 : (count >= 5 ? 54 : 60);
    } else if (dockWidth === 'mini') {
      perTab = 46;
    } else {
      if (tierW >= DOCK_SM_BREAKPOINT_VP) {
        perTab = orbCount >= 2 ? 62 : 72;
      } else if (tierW < 370) {
        perTab = orbCount >= 2 ? 48 : (count >= 5 ? 52 : 60);
      } else {
        perTab = orbCount >= 2 ? 52 : (count >= 6 ? 52 : (count >= 5 ? 56 : 66));
      }
    }
    const maxTarget: number = tierW >= DOCK_SM_BREAKPOINT_VP ? 440 : 356;
    const minCapW: number = Math.max(orbSizeVp, count === 1 ? 64 : 84);
    const desired: number = Math.min(maxTarget, Math.max(minCapW, count * perTab + 12));
    const hasSp: boolean = spCount > 0;
    const sidePad: number = (hasSp || input.customAlign !== 'center') ? pagePad : 12;
    const islandCount: number = 1 + orbCount;
    const gapReserve: number = Math.max(0, islandCount - 1) * gapVp + spCount * 6;
    const maxAvail: number = Math.max(54, Math.floor(winW - sidePad * 2 - orbCount * orbSizeVp - gapReserve));
    capsuleWidthVp = Math.min(desired, maxAvail);
  }

  // 4. 距底间距、自动隐藏位移与图文尺寸
  const bottomMarginVp: number = resolveDockBottomMarginVp(
    input.bottomInset,
    compactViewport,
    input.dockBottomOffsetVp
  );
  const collapseTranslateYVp: number = resolveDockCollapseTranslateYVp(
    input.bottomInset,
    compactViewport,
    orbSizeVp,
    input.dockBottomOffsetVp
  );

  let tabLabelFontSize: number = 10.5;
  if (compactViewport) {
    tabLabelFontSize = 9.5;
  } else if (input.dockCustomOn && input.customCapsuleCount >= 6) {
    tabLabelFontSize = 9;
  } else if (input.dockCustomOn && input.customCapsuleCount >= 5) {
    tabLabelFontSize = 9.5;
  }

  let tabIconFontSize: number = 21;
  if (iconOnly) {
    tabIconFontSize = compactViewport ? 20 : 22;
  } else if (dockWidth === 'mini' || compactViewport) {
    tabIconFontSize = 19;
  } else if (input.dockCustomOn && input.customCapsuleCount >= 5) {
    tabIconFontSize = 19;
  }

  const tabItemSpaceVp: number = (dockWidth === 'mini' || compactViewport) ? 1 : 3;
  const searchOrbIconSize: number = 21;
  const storyOrbIconSize: number = 22;

  return {
    compactViewport: compactViewport,
    gapVp: gapVp,
    orbSizeVp: orbSizeVp,
    capsuleWidthVp: capsuleWidthVp,
    bottomMarginVp: bottomMarginVp,
    collapseTranslateYVp: collapseTranslateYVp,
    tabIconFontSize: tabIconFontSize,
    tabLabelFontSize: tabLabelFontSize,
    tabItemSpaceVp: tabItemSpaceVp,
    searchOrbIconSize: searchOrbIconSize,
    storyOrbIconSize: storyOrbIconSize
  };
}

/** 归一化底栏纵向位置偏移（vp）：负值下移贴底，0 保持原版默认，正值上移抬高 */
export function normalizeDockBottomOffset(raw: number): number {
  if (!Number.isFinite(raw)) {
    return DOCK_BOTTOM_OFFSET_DEFAULT;
  }
  const rounded: number = Math.round(raw);
  return Math.max(DOCK_BOTTOM_OFFSET_MIN, Math.min(DOCK_BOTTOM_OFFSET_MAX, rounded));
}

/** 计算原版默认底栏距屏幕底边距离（vp），兼容紧凑视口与多端安全区 */
export function resolveDockBaseBottomMarginVp(bottomInset: number, compactViewport: boolean): number {
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  return compactViewport ? Math.max(6, safeInset + 4) : (safeInset + 10);
}

/**
 * 计算应用用户高度偏移后的实际底栏距底距离（vp）：
 * - offsetVp = 0 时严格等价于原版 `compact ? Math.max(6, bottomInset + 4) : (bottomInset + 10)`；
 * - 下移受 DOCK_BOTTOM_MARGIN_MIN_VP 保底约束，杜绝在低安全区/分屏/折叠屏上裁切出屏。
 */
export function resolveDockBottomMarginVp(
  bottomInset: number,
  compactViewport: boolean,
  offsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT
): number {
  const base: number = resolveDockBaseBottomMarginVp(bottomInset, compactViewport);
  const offset: number = normalizeDockBottomOffset(offsetVp);
  return Math.max(DOCK_BOTTOM_MARGIN_MIN_VP, base + offset);
}

/** 计算底栏滚动自动隐藏时的下移退出位移（vp），确保抬高底栏后仍能完整滑出底边 */
export function resolveDockCollapseTranslateYVp(
  bottomInset: number,
  compactViewport: boolean,
  orbSizeVp: number,
  offsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT
): number {
  const margin: number = resolveDockBottomMarginVp(bottomInset, compactViewport, offsetVp);
  const safeOrb: number = Number.isFinite(orbSizeVp) && orbSizeVp > 0 ? orbSizeVp : 58;
  return Math.max(112, margin + safeOrb + 16);
}

/**
 * 计算主壳内容区底部避让留白（vp），随底栏位置高度同步联动：
 * - offsetVp = 0 时严格等于 `bottomInset + baseReserveVp + extraVp`（零回归）；
 * - 上移底栏时同步扩大留白，防末尾卡片/按钮被抬高的底栏遮挡；
 * - 下移底栏时按实际生效差值同步收紧留白，同时保底高于底栏顶沿。
 */
export function resolveDockContentReserveVp(
  bottomInset: number,
  baseReserveVp: number,
  extraVp: number = 0,
  offsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT,
  compactViewport: boolean = false
): number {
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  const safeBase: number = Number.isFinite(baseReserveVp) ? Math.max(0, baseReserveVp) : 94;
  const safeExtra: number = Number.isFinite(extraVp) ? extraVp : 0;
  const baseMargin: number = resolveDockBaseBottomMarginVp(safeInset, compactViewport);
  const actualMargin: number = resolveDockBottomMarginVp(safeInset, compactViewport, offsetVp);
  const effectiveDelta: number = actualMargin - baseMargin;
  const minClear: number = actualMargin + (compactViewport ? 62 : 70);
  return Math.max(minClear, safeInset + safeBase + safeExtra + effectiveDelta);
}

export function dockBottomOffsetSummary(offsetVp: number): string {
  const v: number = normalizeDockBottomOffset(offsetVp);
  if (v === 0) {
    return '默认高度';
  }
  if (v < 0) {
    return '下移 ' + String(Math.abs(v)) + ' vp';
  }
  return '上移 ' + String(v) + ' vp';
}

export function dockBottomOffsetBadge(offsetVp: number): string {
  const v: number = normalizeDockBottomOffset(offsetVp);
  if (v === 0) {
    return '默认 0 vp';
  }
  if (v > 0) {
    return '+' + String(v) + ' vp';
  }
  return String(v) + ' vp';
}

/** 判定导航栏「视觉样式与交互微调」配置是否均处于默认状态 */
export function isDockStyleTweaksDefault(
  dockLabelMode: string,
  dockWidth: string,
  dockBarAlign: string,
  dockAlwaysShow: boolean,
  dockCustomSmartGrip: boolean,
  dockActiveBg: boolean = DOCK_ACTIVE_BG_DEFAULT,
  dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT,
  dockDynamicBadgeMode: string = DOCK_DYNAMIC_BADGE_DEFAULT,
  dockFollowSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT
): boolean {
  return normalizeDockLabelMode(dockLabelMode) === DOCK_LABEL_MODE_DEFAULT &&
    normalizeDockWidth(dockWidth) === DOCK_WIDTH_DEFAULT &&
    normalizeDockBarAlign(dockBarAlign) === DOCK_ALIGN_DEFAULT &&
    !dockAlwaysShow &&
    !dockCustomSmartGrip &&
    dockActiveBg === DOCK_ACTIVE_BG_DEFAULT &&
    normalizeDockBottomOffset(dockBottomOffsetVp) === DOCK_BOTTOM_OFFSET_DEFAULT &&
    normalizeDockDynamicBadgeMode(dockDynamicBadgeMode) === DOCK_DYNAMIC_BADGE_DEFAULT &&
    dockFollowSystemScale === DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT &&
    dockFollowSystemHeight === DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
}

/**
 * 解析底部导航栏「常驻显示」开关值（兼容旧版仅存 dockAutoHide 的配置）：
 * - 新字段 dockAlwaysShow 为布尔值时优先采用；
 * - 旧配置仅有 dockAutoHide 时按其反向值迁移（旧版关闭自动隐藏 = 新开关常驻开启）；
 * - 两者均缺失时回落默认关闭（保持现有滚动自动隐藏行为）。
 */
export function resolveDockAlwaysShowFromPrefs(
  savedAlwaysShow: boolean | undefined,
  legacyAutoHide: boolean | undefined
): boolean {
  if (typeof savedAlwaysShow === 'boolean') {
    return savedAlwaysShow;
  }
  if (typeof legacyAutoHide === 'boolean') {
    return !legacyAutoHide;
  }
  return DOCK_ALWAYS_SHOW_DEFAULT;
}

/** 由「常驻显示」开关派生运行时消费的 dockAutoHide（互斥单一真相源） */
export function resolveDockAutoHideFromAlwaysShow(alwaysShow: boolean): boolean {
  return !alwaysShow;
}

export function dockAlwaysShowSubtitle(alwaysShow: boolean): string {
  if (alwaysShow) {
    return '已开启：底部导航栏固定常驻显示，列表上滑不再隐藏（平板 / 手机全端生效）';
  }
  return '关闭时保持原有「上滑隐藏、下滑恢复」；开启后底部导航栏始终常驻，平板 / 大屏浏览更顺手';
}

export function dockAlwaysShowToast(alwaysShow: boolean): string {
  return alwaysShow
    ? '已开启底部导航栏常驻显示'
    : '已恢复底栏滚动自动隐藏（上滑隐藏、下滑恢复）';
}

/**
 * 判定「导航栏自定义」实时画布在「左右分开」对齐下，是否应在指定槽位 token 后插入弹性 Blank：
 * 按当前槽位数组实时查找 slotToken 索引（而非依赖 ForEach 闭包捕获的静态 idx），
 * 确保槽位拖拽换位、左右微调或切换「右手单手」等预设后，分开间距始终落在正确浮岛之间。
 */
export function shouldInsertDockSplitPreviewSpacer(
  slots: string[],
  slotToken: string,
  dockAlign: string
): boolean {
  if (hasDockSpacer(slots) || dockAlign !== 'split' || slots.length < 2) {
    return false;
  }
  const idx: number = slots.indexOf(slotToken);
  if (idx < 0 || idx >= slots.length - 1) {
    return false;
  }
  if (slots.length === 2) {
    return idx === 0;
  }
  if (slots[0] === 'capsule') {
    return idx === 0;
  }
  if (slots[slots.length - 1] === 'capsule') {
    return idx === slots.length - 2;
  }
  return true;
}

export function normalizeDockSlotOrder(raw: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const id: string = String(raw[i] ?? '').trim();
    if (DOCK_ALL_SLOT_IDS.indexOf(id) >= 0 && out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  for (let i = 0; i < DOCK_ALL_SLOT_IDS.length; i++) {
    const id: string = DOCK_ALL_SLOT_IDS[i];
    if (out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

/** 仅用于旧版单字段迁移与兼容：清洗胶囊按键列表 */
export function normalizeDockCapsuleItems(
  raw: string[],
  searchPos: string,
  storyPos: string
): string[] {
  const cleanSearch: string = normalizeDockSearchPos(searchPos);
  const cleanStory: string = normalizeDockStoryPos(storyPos);
  const out: string[] = [];
  let primaryCount: number = 0;

  for (let i = 0; i < raw.length; i++) {
    const id: string = String(raw[i] ?? '').trim();
    if (!isDockValidItemId(id) || out.indexOf(id) >= 0) {
      continue;
    }
    if (id === 'search' && cleanSearch !== 'dock_tab') {
      continue;
    }
    if (id === 'story' && cleanStory !== 'dock_tab') {
      continue;
    }
    if (out.length >= DOCK_MAX_CAPSULE_ITEMS) {
      continue;
    }
    out.push(id);
    if (isDockPrimaryId(id)) {
      primaryCount += 1;
    }
  }

  if (primaryCount === 0) {
    out.unshift('home');
  }
  if (cleanSearch === 'dock_tab' && out.indexOf('search') < 0 && out.length < DOCK_MAX_CAPSULE_ITEMS) {
    out.push('search');
  }
  if (cleanStory === 'dock_tab' && out.indexOf('story') < 0 && out.length < DOCK_MAX_CAPSULE_ITEMS) {
    out.push('story');
  }
  return out;
}

export function buildDefaultDockBottomSlots(storyEntryOn: boolean, swapSearchStoryBtn: boolean): string[] {
  if (storyEntryOn) {
    return swapSearchStoryBtn
      ? ['capsule', 'orb:search', 'orb:story']
      : ['capsule', 'orb:story', 'orb:search'];
  }
  return ['capsule', 'orb:search'];
}

/** 旧版 v1 配置无损迁移至 v2 自由槽位模型 */
export function migrateLegacyDockToV2(
  legacyCapsule: string[],
  legacySlotOrder: string[],
  legacySearchPos: string,
  legacyStoryPos: string,
  legacyAlign: string
): NormalizedDockLayout {
  const cleanSearch: string = normalizeDockSearchPos(legacySearchPos);
  const cleanStory: string = normalizeDockStoryPos(legacyStoryPos);
  const cleanAlign: string = normalizeDockBarAlign(legacyAlign);
  const capsuleItems: string[] = normalizeDockCapsuleItems(legacyCapsule, cleanSearch, cleanStory);
  const oldSlots: string[] = normalizeDockSlotOrder(legacySlotOrder);
  const bottomSlots: string[] = [];
  for (let i = 0; i < oldSlots.length; i++) {
    const s: string = oldSlots[i];
    if (s === 'capsule') {
      if (capsuleItems.length > 0) {
        bottomSlots.push('capsule');
      }
    } else if (s === 'search') {
      if (cleanSearch === 'dock_orb' || cleanSearch === 'both') {
        bottomSlots.push('orb:search');
      }
    } else if (s === 'story') {
      if (cleanStory === 'dock_orb') {
        bottomSlots.push('orb:story');
      }
    }
  }
  const topItems: string[] = [];
  if (cleanSearch === 'top_bar' || cleanSearch === 'both') {
    topItems.push('search');
  }
  return normalizeDockLayoutV2(capsuleItems, bottomSlots, topItems, DOCK_LABEL_MODE_DEFAULT, cleanAlign);
}

/** 统一规范化 v2 高自由度导航栏配置，并执行防死锁与容量上限兜底 */
export function normalizeDockLayoutV2(
  rawCapsuleItems: string[],
  rawBottomSlots: string[],
  rawTopItems: string[],
  rawLabelMode: string,
  rawBarAlign: string
): NormalizedDockLayout {
  const labelMode: string = normalizeDockLabelMode(rawLabelMode);
  const barAlign: string = normalizeDockBarAlign(rawBarAlign);

  // 1. 清洗顶栏自定义扩展项（去重、上限 DOCK_MAX_TOP_ITEMS）
  const topItems: string[] = [];
  for (let i = 0; i < rawTopItems.length; i++) {
    const id: string = String(rawTopItems[i] ?? '').trim();
    if (isDockValidItemId(id) && topItems.indexOf(id) < 0 && topItems.length < DOCK_MAX_TOP_ITEMS) {
      topItems.push(id);
    }
  }

  // 2. 清洗胶囊项（去重、上限 DOCK_MAX_CAPSULE_ITEMS）
  const capsuleItems: string[] = [];
  for (let i = 0; i < rawCapsuleItems.length; i++) {
    const id: string = String(rawCapsuleItems[i] ?? '').trim();
    if (isDockValidItemId(id) && capsuleItems.indexOf(id) < 0 && capsuleItems.length < DOCK_MAX_CAPSULE_ITEMS) {
      capsuleItems.push(id);
    }
  }

  // 3. 清洗底栏槽位（capsule 最多 1 个、独立圆钮不与胶囊重复、合并相邻 spacer 且上限 DOCK_MAX_SPACERS）
  const bottomUsedIds: string[] = capsuleItems.slice();
  const bottomSlots: string[] = [];
  let hasCapsuleSlot: boolean = false;
  let orbCount: number = 0;
  let spacerCount: number = 0;
  const maxOrbs: number = capsuleItems.length > 0 ? DOCK_MAX_BOTTOM_ORBS : DOCK_MAX_BOTTOM_ORBS_NO_CAPSULE;

  for (let i = 0; i < rawBottomSlots.length; i++) {
    const token: string = String(rawBottomSlots[i] ?? '').trim();
    if (token === 'capsule') {
      if (!hasCapsuleSlot && capsuleItems.length > 0) {
        hasCapsuleSlot = true;
        bottomSlots.push('capsule');
      }
      continue;
    }
    if (isDockOrbToken(token)) {
      const id: string = dockOrbItemId(token);
      if (bottomUsedIds.indexOf(id) >= 0) {
        continue;
      }
      if (orbCount >= maxOrbs) {
        continue;
      }
      if (capsuleItems.length + orbCount >= DOCK_MAX_BOTTOM_TOTAL_ITEMS) {
        continue;
      }
      bottomUsedIds.push(id);
      orbCount += 1;
      bottomSlots.push(makeDockOrbToken(id));
      continue;
    }
    if (isDockSpacerToken(token)) {
      if (spacerCount >= DOCK_MAX_SPACERS) {
        continue;
      }
      if (bottomSlots.length > 0 && isDockSpacerToken(bottomSlots[bottomSlots.length - 1])) {
        continue;
      }
      const stableToken: string = (token.startsWith('spacer:') && bottomSlots.indexOf(token) < 0)
        ? token
        : allocateSpacerToken(bottomSlots);
      spacerCount += 1;
      bottomSlots.push(stableToken);
    }
  }

  // 如果胶囊里本来有项但底栏槽位漏了 capsule，自动补入首位
  if (capsuleItems.length > 0 && !hasCapsuleSlot) {
    bottomSlots.unshift('capsule');
    hasCapsuleSlot = true;
  }

  // 若底栏没有任何可视按钮（仅有 spacer），清空孤立 spacer
  const hasAnyBottomIsland: boolean = hasCapsuleSlot || orbCount > 0;
  if (!hasAnyBottomIsland) {
    bottomSlots.length = 0;
  }

  // 4. 防死锁兜底：全局（底栏胶囊 + 底栏圆钮 + 顶栏）至少保留 1 个核心主 Tab
  let primaryCount: number = 0;
  for (let i = 0; i < capsuleItems.length; i++) {
    if (isDockPrimaryId(capsuleItems[i])) {
      primaryCount += 1;
    }
  }
  for (let i = 0; i < bottomSlots.length; i++) {
    if (isDockOrbToken(bottomSlots[i]) && isDockPrimaryId(dockOrbItemId(bottomSlots[i]))) {
      primaryCount += 1;
    }
  }
  for (let i = 0; i < topItems.length; i++) {
    if (isDockPrimaryId(topItems[i])) {
      primaryCount += 1;
    }
  }
  if (primaryCount === 0) {
    if (capsuleItems.length < DOCK_MAX_CAPSULE_ITEMS) {
      capsuleItems.unshift('home');
    } else {
      capsuleItems[0] = 'home';
    }
    if (bottomSlots.indexOf('capsule') < 0) {
      bottomSlots.unshift('capsule');
    }
  }

  // 5. 派生兼容旧字段（保证旧接口与摘要/转场签名完全一致）
  const searchInTop: boolean = topItems.indexOf('search') >= 0;
  const searchInOrb: boolean = bottomSlots.indexOf('orb:search') >= 0;
  const searchInCap: boolean = capsuleItems.indexOf('search') >= 0;
  let searchPos: string = 'hidden';
  if (searchInTop && searchInOrb) {
    searchPos = 'both';
  } else if (searchInTop) {
    searchPos = 'top_bar';
  } else if (searchInOrb) {
    searchPos = 'dock_orb';
  } else if (searchInCap) {
    searchPos = 'dock_tab';
  }

  const storyInOrb: boolean = bottomSlots.indexOf('orb:story') >= 0;
  const storyInCap: boolean = capsuleItems.indexOf('story') >= 0;
  const storyPos: string = storyInOrb ? 'dock_orb' : (storyInCap ? 'dock_tab' : 'hidden');

  const derivedOrder: string[] = [];
  for (let i = 0; i < bottomSlots.length; i++) {
    const t: string = bottomSlots[i];
    if (t === 'capsule' && derivedOrder.indexOf('capsule') < 0) {
      derivedOrder.push('capsule');
    } else if (t === 'orb:search' && derivedOrder.indexOf('search') < 0) {
      derivedOrder.push('search');
    } else if (t === 'orb:story' && derivedOrder.indexOf('story') < 0) {
      derivedOrder.push('story');
    }
  }
  const slotOrder: string[] = normalizeDockSlotOrder(derivedOrder);

  return {
    capsuleItems: capsuleItems,
    bottomSlots: bottomSlots,
    topItems: topItems,
    labelMode: labelMode,
    barAlign: barAlign,
    searchPos: searchPos,
    storyPos: storyPos,
    slotOrder: slotOrder
  };
}

export function dockTabIdToIndex(id: string): number {
  if (id === 'home') {
    return 0;
  }
  if (id === 'dynamic') {
    return 1;
  }
  if (id === 'mine') {
    return 2;
  }
  if (id === 'listen') {
    return 3;
  }
  return -1;
}

export function dockIndexToTabId(idx: number): string {
  if (idx === 0) {
    return 'home';
  }
  if (idx === 1) {
    return 'dynamic';
  }
  if (idx === 2) {
    return 'mine';
  }
  if (idx === 3) {
    return 'listen';
  }
  return 'home';
}

export function dockItemMetaOf(id: string): DockItemMeta | undefined {
  for (let i = 0; i < DOCK_ITEM_CATALOG.length; i++) {
    if (DOCK_ITEM_CATALOG[i].id === id) {
      return DOCK_ITEM_CATALOG[i];
    }
  }
  return undefined;
}

export function dockButtonLabel(id: string): string {
  const m: DockItemMeta | undefined = dockItemMetaOf(id);
  return m !== undefined ? m.label : id;
}

export function dockItemTitle(id: string): string {
  const m: DockItemMeta | undefined = dockItemMetaOf(id);
  return m !== undefined ? m.title : id;
}

export function dockItemDesc(id: string): string {
  const m: DockItemMeta | undefined = dockItemMetaOf(id);
  return m !== undefined ? m.desc : '';
}

export function dockItemSymbol(id: string, active: boolean = false): Resource {
  if (id === 'home') {
    return active ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
  }
  if (id === 'dynamic') {
    return active ? $r('sys.symbol.bolt_fill') : $r('sys.symbol.bolt');
  }
  if (id === 'listen') {
    return active ? $r('sys.symbol.headphones_fill') : $r('sys.symbol.headphones');
  }
  if (id === 'mine') {
    return active ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
  }
  if (id === 'search') {
    return $r('sys.symbol.magnifyingglass');
  }
  if (id === 'story') {
    return active ? $r('sys.symbol.play_circle_fill') : $r('sys.symbol.play_circle');
  }
  if (id === 'history') {
    return active ? $r('sys.symbol.clock_fill') : $r('sys.symbol.clock');
  }
  if (id === 'watch_later') {
    return $r('sys.symbol.play_square');
  }
  if (id === 'fav') {
    return active ? $r('sys.symbol.star_fill') : $r('sys.symbol.star');
  }
  if (id === 'bangumi') {
    return active ? $r('sys.symbol.TV_tv_fill') : $r('sys.symbol.TV_tv');
  }
  if (id === 'cache') {
    return $r('sys.symbol.arrow_down_circle');
  }
  if (id === 'message') {
    return $r('sys.symbol.bell');
  }
  if (id === 'settings') {
    return $r('sys.symbol.gearshape');
  }
  return $r('sys.symbol.square_grid_2x2');
}

export function dockItemRouteName(id: string): string {
  if (id === 'search') {
    return 'search';
  }
  if (id === 'story') {
    return 'story';
  }
  if (id === 'history') {
    return 'history';
  }
  if (id === 'watch_later') {
    return 'watch_later';
  }
  if (id === 'fav') {
    return 'favorites';
  }
  if (id === 'bangumi') {
    return 'favorites_bangumi';
  }
  if (id === 'cache') {
    return 'hub_offline';
  }
  if (id === 'message') {
    return 'messages';
  }
  if (id === 'settings') {
    return 'settings';
  }
  return '';
}

export function dockSlotLabel(token: string): string {
  if (token === 'capsule') {
    return '主导航胶囊';
  }
  if (isDockSpacerToken(token)) {
    return '弹性空白间隔';
  }
  if (isDockOrbToken(token)) {
    return dockItemTitle(dockOrbItemId(token)) + '圆钮';
  }
  if (token === 'search') {
    return '搜索圆钮';
  }
  if (token === 'story') {
    return 'Story 圆钮';
  }
  return token;
}

export function parseDockKeyList(key: string): string[] {
  if (key.trim() === '') {
    return [];
  }
  const parts: string[] = key.split(',');
  const out: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const p: string = parts[i].trim();
    if (p !== '' && out.indexOf(p) < 0) {
      out.push(p);
    }
  }
  return out;
}

export function countPlacedPrimaryTabs(
  capsuleItems: string[],
  bottomSlots: string[],
  topItems: string[]
): number {
  const seen: string[] = [];
  if (bottomSlots.indexOf('capsule') >= 0) {
    for (let i = 0; i < capsuleItems.length; i++) {
      const id: string = capsuleItems[i];
      if (isDockPrimaryId(id) && seen.indexOf(id) < 0) {
        seen.push(id);
      }
    }
  }
  for (let i = 0; i < bottomSlots.length; i++) {
    if (isDockOrbToken(bottomSlots[i])) {
      const id: string = dockOrbItemId(bottomSlots[i]);
      if (isDockPrimaryId(id) && seen.indexOf(id) < 0) {
        seen.push(id);
      }
    }
  }
  for (let i = 0; i < topItems.length; i++) {
    const id: string = topItems[i];
    if (isDockPrimaryId(id) && seen.indexOf(id) < 0) {
      seen.push(id);
    }
  }
  return seen.length;
}

export function isDockItemPlacedAnywhere(
  itemId: string,
  capsuleItems: string[],
  bottomSlots: string[],
  topItems: string[]
): boolean {
  if (bottomSlots.indexOf('capsule') >= 0 && capsuleItems.indexOf(itemId) >= 0) {
    return true;
  }
  if (bottomSlots.indexOf(makeDockOrbToken(itemId)) >= 0) {
    return true;
  }
  if (topItems.indexOf(itemId) >= 0) {
    return true;
  }
  return false;
}

export function hasDockSpacer(bottomSlots: string[]): boolean {
  for (let i = 0; i < bottomSlots.length; i++) {
    if (isDockSpacerToken(bottomSlots[i])) {
      return true;
    }
  }
  return false;
}

export function countDockSpacers(bottomSlots: string[]): number {
  let n: number = 0;
  for (let i = 0; i < bottomSlots.length; i++) {
    if (isDockSpacerToken(bottomSlots[i])) {
      n += 1;
    }
  }
  return n;
}

export function countDockBottomOrbs(bottomSlots: string[]): number {
  let n: number = 0;
  for (let i = 0; i < bottomSlots.length; i++) {
    if (isDockOrbToken(bottomSlots[i])) {
      n += 1;
    }
  }
  return n;
}

export function resolveVisiblePrimaryTabIndices(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  listenEntryOn: boolean,
  dockBottomSlotsKey: string = '',
  dockTopItemsKey: string = ''
): number[] {
  if (!dockCustomOn) {
    return listenEntryOn ? [0, 1, 3, 2] : [0, 1, 2];
  }
  const caps: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const slots: string[] = parseDockKeyList(dockBottomSlotsKey);
  const tops: string[] = parseDockKeyList(dockTopItemsKey);
  const out: number[] = [];

  if (slots.length > 0) {
    for (let i = 0; i < slots.length; i++) {
      const t: string = slots[i];
      if (t === 'capsule') {
        for (let j = 0; j < caps.length; j++) {
          const idx: number = dockTabIdToIndex(caps[j]);
          if (idx >= 0 && out.indexOf(idx) < 0) {
            out.push(idx);
          }
        }
      } else if (isDockOrbToken(t)) {
        const idx: number = dockTabIdToIndex(dockOrbItemId(t));
        if (idx >= 0 && out.indexOf(idx) < 0) {
          out.push(idx);
        }
      }
    }
  } else {
    for (let i = 0; i < caps.length; i++) {
      const idx: number = dockTabIdToIndex(caps[i]);
      if (idx >= 0 && out.indexOf(idx) < 0) {
        out.push(idx);
      }
    }
  }
  for (let i = 0; i < tops.length; i++) {
    const idx: number = dockTabIdToIndex(tops[i]);
    if (idx >= 0 && out.indexOf(idx) < 0) {
      out.push(idx);
    }
  }
  if (out.length === 0) {
    out.push(0);
  }
  return out;
}

export function resolveFirstVisiblePrimaryTab(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  listenEntryOn: boolean,
  dockBottomSlotsKey: string = '',
  dockTopItemsKey: string = ''
): number {
  const list: number[] = resolveVisiblePrimaryTabIndices(
    dockCustomOn, dockCapsuleItemsKey, listenEntryOn, dockBottomSlotsKey, dockTopItemsKey
  );
  return list.length > 0 ? list[0] : 0;
}

export function hasMineTabInDock(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  dockBottomSlotsKey: string = '',
  dockTopItemsKey: string = ''
): boolean {
  if (!dockCustomOn) {
    return true;
  }
  const caps: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const slots: string[] = parseDockKeyList(dockBottomSlotsKey);
  const tops: string[] = parseDockKeyList(dockTopItemsKey);
  if (slots.length > 0) {
    return isDockItemPlacedAnywhere('mine', caps, slots, tops);
  }
  return caps.indexOf('mine') >= 0 || tops.indexOf('mine') >= 0;
}

/** 防死锁：用户移除了「我的」且未在底栏/顶栏任何位置放置「设置」入口时，顶栏自动保留兜底设置圆钮 */
export function needsFallbackTopSettings(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  dockBottomSlotsKey: string,
  dockTopItemsKey: string
): boolean {
  if (!dockCustomOn) {
    return false;
  }
  const caps: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const slots: string[] = parseDockKeyList(dockBottomSlotsKey);
  const tops: string[] = parseDockKeyList(dockTopItemsKey);
  const hasMine: boolean = slots.length > 0
    ? isDockItemPlacedAnywhere('mine', caps, slots, tops)
    : (caps.indexOf('mine') >= 0 || tops.indexOf('mine') >= 0);
  if (hasMine) {
    return false;
  }
  const hasSettings: boolean = slots.length > 0
    ? isDockItemPlacedAnywhere('settings', caps, slots, tops)
    : (caps.indexOf('settings') >= 0 || tops.indexOf('settings') >= 0);
  return !hasSettings;
}

export function resolveCustomTopBarItems(
  dockCustomOn: boolean,
  dockTopItemsKey: string,
  dockSearchPos: string
): string[] {
  if (!dockCustomOn) {
    return [];
  }
  const parsed: string[] = parseDockKeyList(dockTopItemsKey);
  const out: string[] = [];
  for (let i = 0; i < parsed.length; i++) {
    if (isDockValidItemId(parsed[i]) && out.indexOf(parsed[i]) < 0 && out.length < DOCK_MAX_TOP_ITEMS) {
      out.push(parsed[i]);
    }
  }
  if (out.length === 0 && (dockSearchPos === 'top_bar' || dockSearchPos === 'both')) {
    out.push('search');
  }
  return out;
}

export function shouldShowTopSearch(dockCustomOn: boolean, dockSearchPos: string, dockTopItemsKey: string = ''): boolean {
  if (!dockCustomOn) {
    return false;
  }
  const tops: string[] = resolveCustomTopBarItems(dockCustomOn, dockTopItemsKey, dockSearchPos);
  return tops.indexOf('search') >= 0;
}

export function shouldShowDockSearchOrb(dockCustomOn: boolean, dockSearchPos: string): boolean {
  if (!dockCustomOn) {
    return true;
  }
  return dockSearchPos === 'dock_orb' || dockSearchPos === 'both';
}

export function shouldShowDockStoryOrb(
  dockCustomOn: boolean,
  dockStoryPos: string,
  storyEntryOn: boolean
): boolean {
  if (!dockCustomOn) {
    return storyEntryOn;
  }
  return dockStoryPos === 'dock_orb';
}

export function resolveEffectiveDockAlign(
  dockCustomOn: boolean,
  dockBarAlign: string,
  dockLayout: string,
  smartGripOn: boolean,
  smartGripSide: string,
  dockCustomSmartGrip: boolean
): string {
  if (!dockCustomOn) {
    return dockLayout === 'split' ? 'split' : 'center';
  }
  const base: string = normalizeDockBarAlign(dockBarAlign);
  if (dockCustomSmartGrip && smartGripOn && smartGripSide === 'left') {
    if (base === 'right') {
      return 'left';
    }
    if (base === 'left') {
      return 'right';
    }
  }
  return base;
}

export function resolveEffectiveBottomSlotsV2(
  dockBottomSlotsKey: string,
  dockCapsuleItemsKey: string,
  smartGripOn: boolean,
  smartGripSide: string,
  dockCustomSmartGrip: boolean
): string[] {
  const rawSlots: string[] = parseDockKeyList(dockBottomSlotsKey);
  const caps: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const out: string[] = [];
  for (let i = 0; i < rawSlots.length; i++) {
    const t: string = rawSlots[i];
    if (t === 'capsule') {
      if (caps.length > 0 && out.indexOf('capsule') < 0) {
        out.push('capsule');
      }
    } else if (isDockOrbToken(t) && out.indexOf(t) < 0) {
      out.push(t);
    } else if (isDockSpacerToken(t)) {
      if (out.length === 0 || !isDockSpacerToken(out[out.length - 1])) {
        out.push(t);
      }
    }
  }
  if (out.length === 0 && caps.length > 0) {
    out.push('capsule');
  }
  if (dockCustomSmartGrip && smartGripOn && smartGripSide === 'left') {
    return out.slice().reverse();
  }
  return out;
}

export function resolveEffectiveDockSlots(
  dockSlotOrderKey: string,
  dockSearchPos: string,
  dockStoryPos: string,
  smartGripOn: boolean,
  smartGripSide: string,
  dockCustomSmartGrip: boolean
): string[] {
  const order: string[] = normalizeDockSlotOrder(parseDockKeyList(dockSlotOrderKey));
  const showSearchOrb: boolean = dockSearchPos === 'dock_orb' || dockSearchPos === 'both';
  const showStoryOrb: boolean = dockStoryPos === 'dock_orb';
  const visible: string[] = [];
  for (let i = 0; i < order.length; i++) {
    const s: string = order[i];
    if (s === 'capsule') {
      visible.push(s);
    } else if (s === 'search' && showSearchOrb) {
      visible.push(s);
    } else if (s === 'story' && showStoryOrb) {
      visible.push(s);
    }
  }
  if (visible.indexOf('capsule') < 0) {
    visible.unshift('capsule');
  }
  if (dockCustomSmartGrip && smartGripOn && smartGripSide === 'left') {
    return visible.reverse();
  }
  return visible;
}

export function detectDockPresetId(cfg: DockCustomSnapshot): string {
  if (!cfg.dockCustomOn) {
    return 'default';
  }
  const hasExtraTop: boolean = cfg.dockTopItems.length > 1 ||
    (cfg.dockTopItems.length === 1 && cfg.dockTopItems[0] !== 'search');
  if (hasExtraTop || hasDockSpacer(cfg.dockBottomSlots) || cfg.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY) {
    return 'custom';
  }
  for (let i = 0; i < cfg.dockCapsuleItems.length; i++) {
    if (!isDockPrimaryId(cfg.dockCapsuleItems[i])) {
      return 'custom';
    }
  }
  for (let i = 0; i < cfg.dockBottomSlots.length; i++) {
    const t: string = cfg.dockBottomSlots[i];
    if (isDockOrbToken(t) && t !== 'orb:search' && t !== 'orb:story') {
      return 'custom';
    }
  }
  const capIdx: number = cfg.dockBottomSlots.indexOf('capsule');
  const searchOrbIdx: number = cfg.dockBottomSlots.indexOf('orb:search');
  if (cfg.dockTopItems.length === 0 && searchOrbIdx >= 0 && capIdx >= 0 &&
    searchOrbIdx < capIdx && cfg.dockBarAlign === 'split') {
    return 'right_hand';
  }
  if (cfg.dockTopItems.length === 1 && cfg.dockTopItems[0] === 'search' &&
    searchOrbIdx < 0 && capIdx >= 0 && cfg.dockBarAlign === 'center') {
    return 'top_search';
  }
  if (cfg.dockTopItems.length === 1 && cfg.dockTopItems[0] === 'search' &&
    searchOrbIdx < 0 && capIdx >= 0 && cfg.dockBarAlign === 'right') {
    return 'right_top_search';
  }
  return 'custom';
}

export function summarizeDockCustom(cfg: DockCustomSnapshot): string {
  if (!cfg.dockCustomOn) {
    return '默认布局';
  }
  const preset: string = detectDockPresetId(cfg);
  if (preset === 'right_hand') {
    return '右手单手';
  }
  if (preset === 'top_search') {
    return '顶部搜索';
  }
  if (preset === 'right_top_search') {
    return '顶搜 · 靠右';
  }
  const capCount: number = cfg.dockBottomSlots.indexOf('capsule') >= 0 ? cfg.dockCapsuleItems.length : 0;
  const orbCount: number = countDockBottomOrbs(cfg.dockBottomSlots);
  const topCount: number = cfg.dockTopItems.length;
  const bottomTotal: number = capCount + orbCount;
  const parts: string[] = [];
  if (cfg.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY) {
    parts.push('仅图标');
  }
  parts.push('底' + String(bottomTotal) + '项');
  if (topCount > 0) {
    parts.push('顶' + String(topCount) + '项');
  }
  if (hasDockSpacer(cfg.dockBottomSlots)) {
    parts.push('含间隔');
  }
  return parts.join(' · ');
}
