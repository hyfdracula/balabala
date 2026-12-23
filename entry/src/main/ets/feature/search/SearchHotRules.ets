/**
 * 搜索页「B 站热搜」完整榜单纯逻辑规则与数据结构（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一规范化 Web（/x/web-interface/wbi/search/square）、App（/x/v2/search/trending/ranking）
 *   与兜底热词（s.search.bilibili.com/main/hotword）三种返回结构；
 * - 负责商业广告过滤、去重、顺序重排（1-based）、官标链接 HTTPS 规范化与热度值格式化；
 * - 管理搜索主页预览条数（保持既有 14 条密度与宽屏 7x2 平衡）与完整榜单（默认 50 条）的分层裁剪规则。
 */

export const SEARCH_HOT_PREVIEW_LIMIT: number = 14;
export const SEARCH_HOT_FULL_LIMIT: number = 50;
export const SEARCH_HOT_WEB_MAX_LIMIT: number = 50;
export const SEARCH_HOT_MIN_LIMIT: number = 1;
export const SEARCH_HOT_SHEET_TWO_COL_MIN_WIDTH_VP: number = 560;

export interface SearchHotItem {
  /** 稳定纯唯一键（供 ForEach / LazyForEach 使用，严禁含名次、下标、热度或图标 URL） */
  id: string;
  /** 清洗去重后的榜单名次（1-based） */
  rank: number;
  /** 榜单展示标题（优先 show_name，回退 keyword） */
  showName: string;
  /** 点击触发搜索的实际关键词（优先 keyword，回退 show_name） */
  keyword: string;
  /** 官方热词角标图片 HTTPS 地址（如 热 / 新 / 梗 / 上升，无则为空） */
  icon: string;
  /** 实时热度分（无则为 0） */
  heatScore: number;
  /** 官方词条分类码（无则为 0） */
  wordType: number;
}

/** 限制请求条数在合法区间 [1, 50]（Web /x/web-interface/wbi/search/square 超过 50 会返回 -400） */
export function clampSearchHotLimit(rawLimit: number): number {
  if (!Number.isFinite(rawLimit) || rawLimit <= 0) {
    return SEARCH_HOT_FULL_LIMIT;
  }
  const n: number = Math.floor(rawLimit);
  if (n < SEARCH_HOT_MIN_LIMIT) {
    return SEARCH_HOT_MIN_LIMIT;
  }
  if (n > SEARCH_HOT_WEB_MAX_LIMIT) {
    return SEARCH_HOT_WEB_MAX_LIMIT;
  }
  return n;
}

/** 规范化热搜角标图片 URL：统一升级为 HTTPS，过滤非法/空白链接 */
export function normalizeSearchHotIconUrl(raw: string | undefined | null): string {
  if (raw === undefined || raw === null) {
    return '';
  }
  let url: string = raw.trim();
  if (url === '') {
    return '';
  }
  if (url.startsWith('//')) {
    url = 'https:' + url;
  } else if (url.startsWith('http://')) {
    url = 'https://' + url.substring(7);
  }
  if (!url.startsWith('https://')) {
    return '';
  }
  return url;
}

function readRawString(obj: Record<string, Object>, key: string): string {
  const v: Object | undefined = obj[key];
  if (v === undefined || v === null) {
    return '';
  }
  if (typeof v === 'string') {
    return v;
  }
  if (typeof v === 'number' || typeof v === 'boolean') {
    return String(v);
  }
  return '';
}

function readRawNumber(obj: Record<string, Object>, key: string): number {
  const v: Object | undefined = obj[key];
  if (v === undefined || v === null) {
    return 0;
  }
  if (typeof v === 'number') {
    return Number.isFinite(v) ? v : 0;
  }
  if (typeof v === 'string') {
    const parsed: number = Number(v.trim());
    return Number.isFinite(parsed) ? parsed : 0;
  }
  return 0;
}

function readRawRecord(v: Object | undefined | null): Record<string, Object> | null {
  if (v === undefined || v === null || typeof v !== 'object' || Array.isArray(v)) {
    return null;
  }
  return v as Record<string, Object>;
}

/** 判定单条热搜原始对象是否为商业推广词条 */
export function isCommercialSearchHotRaw(obj: Record<string, Object>): boolean {
  const commFlag: Object | undefined = obj['is_commercial'];
  if (commFlag === true) {
    return true;
  }
  if (typeof commFlag === 'number' && commFlag > 0) {
    return true;
  }
  if (typeof commFlag === 'string') {
    const clean: string = commFlag.trim().toLowerCase();
    if (clean === '1' || clean === 'true') {
      return true;
    }
  }
  const business: string = readRawString(obj, 'business').trim().toLowerCase();
  const gotoVal: string = readRawString(obj, 'goto').trim().toLowerCase();
  if (business === 'ad' || gotoVal === 'ad') {
    return true;
  }
  const statDatas: Record<string, Object> | null = readRawRecord(obj['stat_datas']);
  if (statDatas !== null) {
    const statComm: Object | undefined = statDatas['is_commercial'];
    if (statComm === true || (typeof statComm === 'number' && statComm > 0)) {
      return true;
    }
    if (typeof statComm === 'string') {
      const cleanStat: string = statComm.trim().toLowerCase();
      if (cleanStat === '1' || cleanStat === 'true') {
        return true;
      }
    }
  }
  return false;
}

/**
 * 解析 B 站热搜原始数组为结构化榜单条目：
 * - 过滤商业推广词、空词条与大小写重复词条；
 * - 保留官方展示名（show_name）与实际检索词（keyword）的精确语义；
 * - 统一顺序重排 1..N，避免过滤后出现断号或重号；
 * - 生成仅依赖规范化关键词的纯稳定 id，符合 ArkUI ForEach / LazyForEach 键约束。
 */
export function parseSearchHotItemList(
  rawList: Object | null | undefined,
  maxCount: number = SEARCH_HOT_FULL_LIMIT
): SearchHotItem[] {
  if (rawList === undefined || rawList === null || !Array.isArray(rawList)) {
    return [];
  }
  const cap: number = clampSearchHotLimit(maxCount);
  const arr: Object[] = rawList as Object[];
  const out: SearchHotItem[] = [];
  const seen: Set<string> = new Set<string>();

  for (let i = 0; i < arr.length && out.length < cap; i++) {
    const obj: Record<string, Object> | null = readRawRecord(arr[i]);
    if (obj === null || isCommercialSearchHotRaw(obj)) {
      continue;
    }
    const rawShow: string = readRawString(obj, 'show_name').trim();
    const rawKw: string = readRawString(obj, 'keyword').trim();
    const showName: string = rawShow !== '' ? rawShow : rawKw;
    const keyword: string = rawKw !== '' ? rawKw : rawShow;
    if (showName === '' || keyword === '') {
      continue;
    }
    const normKey: string = keyword.toLowerCase();
    if (seen.has(normKey)) {
      continue;
    }
    seen.add(normKey);
    const heatScore: number = Math.max(0, Math.floor(readRawNumber(obj, 'heat_score')));
    const wordType: number = Math.max(0, Math.floor(readRawNumber(obj, 'word_type')));
    const icon: string = normalizeSearchHotIconUrl(readRawString(obj, 'icon'));
    out.push({
      id: 'hot_' + normKey,
      rank: out.length + 1,
      showName: showName,
      keyword: keyword,
      icon: icon,
      heatScore: heatScore,
      wordType: wordType
    });
  }
  return out;
}

/** 裁剪搜索主页卡片的预览条目（默认保持 14 条，兼顾手机纵览与平板/折叠双列 7x2 对齐） */
export function sliceSearchHotPreview(
  items: SearchHotItem[],
  previewLimit: number = SEARCH_HOT_PREVIEW_LIMIT
): SearchHotItem[] {
  const cap: number = previewLimit > 0 ? Math.floor(previewLimit) : SEARCH_HOT_PREVIEW_LIMIT;
  if (items.length <= cap) {
    return items.slice();
  }
  return items.slice(0, cap);
}

/** 是否存在超出主页预览条数的更多热搜（决定卡片底部是否展示「查看完整榜单（共 N 条）」） */
export function hasMoreSearchHotItems(
  totalCount: number,
  previewLimit: number = SEARCH_HOT_PREVIEW_LIMIT
): boolean {
  const cap: number = previewLimit > 0 ? Math.floor(previewLimit) : SEARCH_HOT_PREVIEW_LIMIT;
  return totalCount > cap;
}

/** 点击热搜条目时解析实际提交搜索的关键词（优先官方 keyword，回退 showName） */
export function resolveSearchHotQuery(item: SearchHotItem): string {
  const kw: string = item.keyword.trim();
  if (kw !== '') {
    return kw;
  }
  return item.showName.trim();
}

/** 判断两条热搜快照是否内容完全一致（供 ArrayDataSource.sync 精准最小差分，避免刷新闪动） */
export function sameSearchHotItem(a: SearchHotItem, b: SearchHotItem): boolean {
  return a.id === b.id &&
    a.rank === b.rank &&
    a.showName === b.showName &&
    a.keyword === b.keyword &&
    a.icon === b.icon &&
    a.heatScore === b.heatScore &&
    a.wordType === b.wordType;
}

/** 格式化热搜热度值（0 或非法返回空串，避免占位噪音） */
export function formatSearchHotHeat(heatScore: number): string {
  if (!Number.isFinite(heatScore) || heatScore <= 0) {
    return '';
  }
  if (heatScore >= 100000000) {
    return (heatScore / 100000000).toFixed(1) + '亿';
  }
  if (heatScore >= 10000) {
    return (heatScore / 10000).toFixed(1) + '万';
  }
  return String(Math.floor(heatScore));
}

/** 按完整榜单容器实测宽度决定列数（平板/折叠屏下 bindSheet 实际宽度受限，必须按容器实测宽度而非全局窗口宽度分栏） */
export function resolveSearchHotSheetColumns(sheetWidthVp: number): number {
  return Number.isFinite(sheetWidthVp) && sheetWidthVp >= SEARCH_HOT_SHEET_TWO_COL_MIN_WIDTH_VP ? 2 : 1;
}

/** 打开完整榜单时，若当前仅拿到降级短列表（<= 预览条数）且未在刷新，自动补拉完整 50 条榜单 */
export function shouldAutoRefreshFullHotRanking(
  currentCount: number,
  isRefreshing: boolean,
  previewLimit: number = SEARCH_HOT_PREVIEW_LIMIT
): boolean {
  if (isRefreshing) {
    return false;
  }
  const cap: number = previewLimit > 0 ? Math.floor(previewLimit) : SEARCH_HOT_PREVIEW_LIMIT;
  return currentCount <= cap;
}
