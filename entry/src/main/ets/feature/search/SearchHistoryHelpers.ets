/**
 * 搜索历史纯逻辑引擎（零 SDK 依赖，可直接由 Node 纯逻辑单测校验）：
 * - 统一规范化、去重、上限裁剪、单条新增、单条删除与单条编辑合并规则；
 * - 由 PrefsStore 持久化层与 SearchPage 界面层共同复用，确保内存状态、落盘数据与回显完全一致。
 */
export const SEARCH_HISTORY_MAX_ITEMS: number = 16;

export type SearchHistoryUpdateStatus = 'updated' | 'merged' | 'unchanged' | 'empty' | 'not_found';

export interface SearchHistoryUpdateResult {
  list: string[];
  changed: boolean;
  status: SearchHistoryUpdateStatus;
}

/** 清洗并去重搜索历史列表（保留首次出现顺序，剔除空白与非法元素，上限裁剪） */
export function normalizeSearchHistoryList(
  raw: Object | null | undefined,
  maxItems: number = SEARCH_HISTORY_MAX_ITEMS
): string[] {
  if (raw === null || raw === undefined || !Array.isArray(raw)) {
    return [];
  }
  const limit: number = maxItems > 0 ? Math.floor(maxItems) : SEARCH_HISTORY_MAX_ITEMS;
  const arr: Object[] = raw as Object[];
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < arr.length && out.length < limit; i++) {
    const item: Object = arr[i];
    if (typeof item !== 'string') {
      continue;
    }
    const clean: string = item.trim();
    if (clean === '' || seen.has(clean)) {
      continue;
    }
    seen.add(clean);
    out.push(clean);
  }
  return out;
}

/** 安全解析本地持久化的搜索历史 JSON 字符串 */
export function parseSearchHistoryJson(
  raw: string,
  maxItems: number = SEARCH_HISTORY_MAX_ITEMS
): string[] {
  if (raw.trim() === '') {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    return normalizeSearchHistoryList(parsed, maxItems);
  } catch (_e) {
    return [];
  }
}

/** 新增一条搜索历史（置顶并去重，超出上限截断末尾） */
export function addSearchHistoryItem(
  list: string[],
  keyword: string,
  maxItems: number = SEARCH_HISTORY_MAX_ITEMS
): string[] {
  const limit: number = maxItems > 0 ? Math.floor(maxItems) : SEARCH_HISTORY_MAX_ITEMS;
  const normalized: string[] = normalizeSearchHistoryList(list, limit);
  const kw: string = keyword.trim();
  if (kw === '') {
    return normalized;
  }
  const next: string[] = [kw];
  for (let i = 0; i < normalized.length && next.length < limit; i++) {
    if (normalized[i] !== kw) {
      next.push(normalized[i]);
    }
  }
  return next;
}

/** 按条删除指定搜索历史关键词（保持其余条目原有先后顺序） */
export function removeSearchHistoryItem(
  list: string[],
  keyword: string,
  maxItems: number = SEARCH_HISTORY_MAX_ITEMS
): string[] {
  const limit: number = maxItems > 0 ? Math.floor(maxItems) : SEARCH_HISTORY_MAX_ITEMS;
  const normalized: string[] = normalizeSearchHistoryList(list, limit);
  const target: string = keyword.trim();
  if (target === '') {
    return normalized;
  }
  const out: string[] = [];
  for (let i = 0; i < normalized.length; i++) {
    if (normalized[i] !== target && normalized[i] !== keyword) {
      out.push(normalized[i]);
    }
  }
  return out;
}

/**
 * 编辑单条搜索历史：
 * - 新词空白 -> 返回 empty，不误删；
 * - 目标不存在 -> 返回 not_found；
 * - 内容无变化 -> 返回 unchanged；
 * - 新词不重复 -> 原位替换并返回 updated；
 * - 新词与现有条目重复 -> 合并去重（保留更靠前/更近期的位置）并返回 merged。
 */
export function updateSearchHistoryItem(
  list: string[],
  oldKeyword: string,
  newKeyword: string,
  maxItems: number = SEARCH_HISTORY_MAX_ITEMS
): SearchHistoryUpdateResult {
  const limit: number = maxItems > 0 ? Math.floor(maxItems) : SEARCH_HISTORY_MAX_ITEMS;
  const normalized: string[] = normalizeSearchHistoryList(list, limit);
  const oldClean: string = oldKeyword.trim();
  const newClean: string = newKeyword.trim();
  if (newClean === '') {
    return { list: normalized, changed: false, status: 'empty' };
  }
  let targetIdx: number = -1;
  for (let i = 0; i < normalized.length; i++) {
    if (normalized[i] === oldClean || normalized[i] === oldKeyword) {
      targetIdx = i;
      break;
    }
  }
  if (targetIdx < 0) {
    return { list: normalized, changed: false, status: 'not_found' };
  }
  if (normalized[targetIdx] === newClean) {
    return { list: normalized, changed: false, status: 'unchanged' };
  }
  let hasDuplicate: boolean = false;
  for (let i = 0; i < normalized.length; i++) {
    if (i !== targetIdx && normalized[i] === newClean) {
      hasDuplicate = true;
      break;
    }
  }
  const mapped: string[] = [];
  for (let i = 0; i < normalized.length; i++) {
    mapped.push(i === targetIdx ? newClean : normalized[i]);
  }
  const deduped: string[] = normalizeSearchHistoryList(mapped, limit);
  return {
    list: deduped,
    changed: true,
    status: hasDuplicate ? 'merged' : 'updated'
  };
}

/** 当历史被删空或清空时自动退出编辑管理态，避免残留空编辑态 */
export function resolveHistoryEditModeAfterMutation(
  nextHistory: string[],
  currentEditMode: boolean
): boolean {
  if (!currentEditMode) {
    return false;
  }
  return nextHistory.length > 0;
}

/** 拦截长按抬手后紧随而来的误触点击（与全站 420ms 长按手势配对） */
export function shouldSuppressHistoryTapAfterLongPress(
  lastLongPressAtMs: number,
  nowMs: number,
  guardWindowMs: number = 600
): boolean {
  if (lastLongPressAtMs <= 0) {
    return false;
  }
  const delta: number = nowMs - lastLongPressAtMs;
  return delta >= 0 && delta < guardWindowMs;
}

/**
 * 计算搜索历史胶囊内文本最大宽度（vp）：
 * - ArkUI Flex(Wrap) 下的 Row 若仅靠 constraintSize({ maxWidth: '100%' }) + Text.flexShrink(1)，
 *   超长文本不会主动为右侧 16vp 删除角标让位，会导致角标顶出胶囊边框；
 * - 显式扣除页边距、胶囊右外边距、左右内边距与编辑态角标占位后，确保短词自然贴合、超长词省略号收口且角标严格位于边框内。
 */
export function computeSearchHistoryTextMaxWidth(
  winWidthVp: number,
  pagePadVp: number,
  editMode: boolean
): number {
  const safeWinW: number = Number.isFinite(winWidthVp) && winWidthVp > 120 ? winWidthVp : 390;
  const safePad: number = Number.isFinite(pagePadVp) && pagePadVp >= 0 ? pagePadVp : 16;
  const flexW: number = Math.max(160, safeWinW - safePad * 2);
  const chipRightMargin: number = 8;
  // 普通态：左13 + 右13 + 2px 描边安全余量；编辑态：左12 + 右8 + 间距6 + 角标16 + 2px 描边安全余量
  const chromeW: number = editMode ? 44 : 28;
  return Math.max(88, Math.floor(flexW - chipRightMargin - chromeW));
}
