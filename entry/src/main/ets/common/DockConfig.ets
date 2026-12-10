export const DOCK_PRIMARY_IDS: string[] = ['home', 'dynamic', 'listen', 'mine'];
export const DOCK_ALL_CAPSULE_IDS: string[] = ['home', 'dynamic', 'listen', 'mine', 'search', 'story'];
export const DOCK_ALL_SLOT_IDS: string[] = ['capsule', 'story', 'search'];

export const DOCK_SEARCH_POS_DEFAULT: string = 'dock_orb';
export const DOCK_STORY_POS_DEFAULT: string = 'hidden';
export const DOCK_ALIGN_DEFAULT: string = 'center';

export const DEFAULT_DOCK_CAPSULE_ITEMS: string[] = ['home', 'dynamic', 'listen', 'mine'];
export const DEFAULT_DOCK_SLOT_ORDER: string[] = ['capsule', 'story', 'search'];

export interface DockCustomSnapshot {
  dockCustomOn: boolean;
  dockSearchPos: string;
  dockStoryPos: string;
  dockBarAlign: string;
  dockCapsuleItems: string[];
  dockSlotOrder: string[];
  dockCustomSmartGrip: boolean;
}

export function isDockPrimaryId(id: string): boolean {
  return id === 'home' || id === 'dynamic' || id === 'listen' || id === 'mine';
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
    if (DOCK_ALL_CAPSULE_IDS.indexOf(id) < 0 || out.indexOf(id) >= 0) {
      continue;
    }
    if (id === 'search' && cleanSearch !== 'dock_tab') {
      continue;
    }
    if (id === 'story' && cleanStory !== 'dock_tab') {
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
  if (cleanSearch === 'dock_tab' && out.indexOf('search') < 0) {
    out.push('search');
  }
  if (cleanStory === 'dock_tab' && out.indexOf('story') < 0) {
    out.push('story');
  }
  return out;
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

export function dockButtonLabel(id: string): string {
  if (id === 'home') {
    return '首页';
  }
  if (id === 'dynamic') {
    return '动态';
  }
  if (id === 'listen') {
    return '听';
  }
  if (id === 'mine') {
    return '我的';
  }
  if (id === 'search') {
    return '搜索';
  }
  if (id === 'story') {
    return '连刷';
  }
  return id;
}

export function dockSlotLabel(id: string): string {
  if (id === 'capsule') {
    return '主导航胶囊';
  }
  if (id === 'search') {
    return '搜索圆钮';
  }
  if (id === 'story') {
    return 'Story 圆钮';
  }
  return id;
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

export function resolveVisiblePrimaryTabIndices(
  dockCustomOn: boolean,
  dockCapsuleItemsKey: string,
  listenEntryOn: boolean
): number[] {
  if (!dockCustomOn) {
    return listenEntryOn ? [0, 1, 3, 2] : [0, 1, 2];
  }
  const ids: string[] = parseDockKeyList(dockCapsuleItemsKey);
  const out: number[] = [];
  for (let i = 0; i < ids.length; i++) {
    const idx: number = dockTabIdToIndex(ids[i]);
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
  listenEntryOn: boolean
): number {
  const list: number[] = resolveVisiblePrimaryTabIndices(dockCustomOn, dockCapsuleItemsKey, listenEntryOn);
  return list.length > 0 ? list[0] : 0;
}

export function hasMineTabInDock(dockCustomOn: boolean, dockCapsuleItemsKey: string): boolean {
  if (!dockCustomOn) {
    return true;
  }
  return parseDockKeyList(dockCapsuleItemsKey).indexOf('mine') >= 0;
}

export function shouldShowTopSearch(dockCustomOn: boolean, dockSearchPos: string): boolean {
  return dockCustomOn && (dockSearchPos === 'top_bar' || dockSearchPos === 'both');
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
  const slots: string[] = normalizeDockSlotOrder(cfg.dockSlotOrder);
  if (cfg.dockSearchPos === 'dock_orb' && cfg.dockBarAlign === 'split' &&
    slots.indexOf('search') < slots.indexOf('capsule')) {
    return 'right_hand';
  }
  if (cfg.dockSearchPos === 'top_bar' && cfg.dockBarAlign === 'center') {
    return 'top_search';
  }
  if (cfg.dockSearchPos === 'top_bar' && cfg.dockBarAlign === 'right') {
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
  const parts: string[] = [];
  if (cfg.dockSearchPos === 'top_bar') {
    parts.push('顶栏搜索');
  } else if (cfg.dockSearchPos === 'both') {
    parts.push('双搜索');
  } else if (cfg.dockSearchPos === 'dock_tab') {
    parts.push('搜索入栏');
  } else if (cfg.dockSearchPos === 'hidden') {
    parts.push('藏搜索');
  }
  if (cfg.dockBarAlign === 'right') {
    parts.push('靠右');
  } else if (cfg.dockBarAlign === 'left') {
    parts.push('靠左');
  } else if (cfg.dockBarAlign === 'split') {
    parts.push('分开');
  }
  if (parts.length === 0) {
    return '已自定义 · ' + cfg.dockCapsuleItems.length + ' 键';
  }
  return parts.join(' · ');
}
