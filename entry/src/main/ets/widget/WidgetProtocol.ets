/**
 * 桌面小卡片（ArkTS Service Widget）纯逻辑协议与数据格式化核心：
 * - 零 HarmonyOS Kit 依赖，供 EntryFormAbility、主应用 WidgetSyncBridge 与 Node 单测共享；
 * - 统一维护卡片五元组常量、尺寸归一化、B 站热门/热搜容灾解析、换一换循环分页、
 *   平铺 LocalStorageProp 绑定载荷构建、以及卡片 router/message 跨进程意图编解码。
 */

export const WIDGET_BUNDLE_NAME: string = 'com.balabala.app';
export const WIDGET_MODULE_NAME: string = 'entry';
export const WIDGET_ABILITY_NAME: string = 'EntryFormAbility';
export const WIDGET_ENTRY_ABILITY_NAME: string = 'EntryAbility';

export const WIDGET_FORM_RCMD: string = 'rcmd_widget';
export const WIDGET_FORM_QUICK: string = 'quick_widget';

export const WIDGET_DIM_2X2: string = '2*2';
export const WIDGET_DIM_2X4: string = '2*4';
export const WIDGET_DIM_4X4: string = '4*4';

export const WIDGET_DIM_CODE_2X2: number = 2;
export const WIDGET_DIM_CODE_2X4: number = 3;
export const WIDGET_DIM_CODE_4X4: number = 4;

export type WidgetDataSource = 'auto' | 'popular';
export const WIDGET_DATA_SOURCE_AUTO: WidgetDataSource = 'auto';
export const WIDGET_DATA_SOURCE_POPULAR: WidgetDataSource = 'popular';
export const WIDGET_DATA_SOURCE_DEFAULT: WidgetDataSource = WIDGET_DATA_SOURCE_AUTO;

export const WIDGET_SNAPSHOT_VERSION: number = 1;
export const WIDGET_MAX_POOL_VIDEOS: number = 18;
export const WIDGET_MAX_HOT_ITEMS: number = 10;
export const WIDGET_STALE_TTL_MS: number = 15 * 60 * 1000;

export const WIDGET_ACTION_VIDEO: string = 'video';
export const WIDGET_ACTION_SEARCH: string = 'search';
export const WIDGET_ACTION_TAB_HOME: string = 'tab_home';
export const WIDGET_ACTION_TAB_DYNAMIC: string = 'tab_dynamic';
export const WIDGET_ACTION_WATCH_LATER: string = 'watch_later';
export const WIDGET_ACTION_HISTORY: string = 'history';
export const WIDGET_ACTION_FAVORITES: string = 'favorites';

export const WIDGET_MSG_NEXT_RCMD: string = 'next_rcmd';
export const WIDGET_MSG_REFRESH_RCMD: string = 'refresh_rcmd';
export const WIDGET_MSG_REFRESH_HOT: string = 'refresh_hot';

export interface WidgetVideoItem {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  ownerName: string;
  coverUrl: string;
  viewCount: number;
  durationSec: number;
  badge: string;
}

export interface WidgetHotItem {
  keyword: string;
  showName: string;
  badge: string;
}

export interface WidgetSnapshot {
  version: number;
  updatedAtMs: number;
  sourceMode: WidgetDataSource;
  videos: WidgetVideoItem[];
  hotItems: WidgetHotItem[];
}

export interface WidgetFormRecord {
  formId: string;
  formName: string;
  dimension: string;
  pageOffset: number;
  updatedAtMs: number;
}

export interface WidgetRouterAction {
  seq: number;
  ts: number;
  action: string;
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  ownerName: string;
  keyword: string;
}

export interface WidgetMessageCommand {
  action: string;
}

export interface WidgetFormManagerSpec {
  bundleName: string;
  abilityName: string;
  moduleName: string;
  formName: string;
  dimensionCode: number;
}

export function normalizeWidgetDataSource(raw: string | undefined | null): WidgetDataSource {
  const clean: string = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  if (clean === WIDGET_DATA_SOURCE_POPULAR) {
    return WIDGET_DATA_SOURCE_POPULAR;
  }
  return WIDGET_DATA_SOURCE_AUTO;
}

export function widgetDataSourceLabel(mode: WidgetDataSource): string {
  return mode === WIDGET_DATA_SOURCE_POPULAR ? '全站热门' : '智能跟随首页推荐';
}

export function widgetDataSourceBadge(mode: WidgetDataSource): string {
  return mode === WIDGET_DATA_SOURCE_POPULAR ? '全站热门' : '精选推荐';
}

export function normalizeWidgetDimension(raw: Object | undefined | null, fallback: string = WIDGET_DIM_2X4): string {
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    const code: number = Math.floor(raw);
    if (code === WIDGET_DIM_CODE_2X2) {
      return WIDGET_DIM_2X2;
    }
    if (code === WIDGET_DIM_CODE_2X4) {
      return WIDGET_DIM_2X4;
    }
    if (code === WIDGET_DIM_CODE_4X4) {
      return WIDGET_DIM_4X4;
    }
    return fallback;
  }
  if (typeof raw === 'string') {
    const clean: string = raw.trim().replace(/\s+/g, '').replace('x', '*').replace('X', '*');
    if (clean === WIDGET_DIM_2X2 || clean === '2') {
      return WIDGET_DIM_2X2;
    }
    if (clean === WIDGET_DIM_2X4 || clean === '3') {
      return WIDGET_DIM_2X4;
    }
    if (clean === WIDGET_DIM_4X4 || clean === '4') {
      return WIDGET_DIM_4X4;
    }
  }
  return fallback;
}

export function dimensionCodeOf(dimStr: string): number {
  const norm: string = normalizeWidgetDimension(dimStr, WIDGET_DIM_2X4);
  if (norm === WIDGET_DIM_2X2) {
    return WIDGET_DIM_CODE_2X2;
  }
  if (norm === WIDGET_DIM_4X4) {
    return WIDGET_DIM_CODE_4X4;
  }
  return WIDGET_DIM_CODE_2X4;
}

export function visibleVideoCountForDimension(dimStr: string): number {
  const norm: string = normalizeWidgetDimension(dimStr, WIDGET_DIM_2X4);
  return norm === WIDGET_DIM_4X4 ? 3 : 1;
}

export function normalizeWidgetFormName(raw: Object | undefined | null): string {
  if (typeof raw === 'string') {
    const clean: string = raw.trim();
    if (clean === WIDGET_FORM_QUICK) {
      return WIDGET_FORM_QUICK;
    }
    if (clean === WIDGET_FORM_RCMD) {
      return WIDGET_FORM_RCMD;
    }
  }
  return WIDGET_FORM_RCMD;
}

export function buildOpenFormManagerSpec(
  formName: string,
  dimensionStr: string,
  runtimeBundleName?: string
): WidgetFormManagerSpec {
  const safeName: string = normalizeWidgetFormName(formName);
  let safeDim: string = normalizeWidgetDimension(dimensionStr, WIDGET_DIM_2X4);
  if (safeName === WIDGET_FORM_QUICK && safeDim === WIDGET_DIM_4X4) {
    safeDim = WIDGET_DIM_2X4;
  }
  const cleanBundle: string = typeof runtimeBundleName === 'string' && runtimeBundleName.trim() !== ''
    ? runtimeBundleName.trim()
    : WIDGET_BUNDLE_NAME;
  return {
    bundleName: cleanBundle,
    abilityName: WIDGET_ABILITY_NAME,
    moduleName: WIDGET_MODULE_NAME,
    formName: safeName,
    dimensionCode: dimensionCodeOf(safeDim)
  };
}

export function normalizeWidgetCoverUrl(rawUrl: string): string {
  let clean: string = rawUrl.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('//')) {
    clean = 'https:' + clean;
  } else if (clean.startsWith('http://')) {
    clean = 'https://' + clean.substring(7);
  }
  if (!clean.startsWith('https://')) {
    return '';
  }
  const atIdx: number = clean.indexOf('@');
  const qIdx: number = clean.indexOf('?');
  const base: string = atIdx >= 0 ? clean.substring(0, atIdx) : (qIdx >= 0 ? clean.substring(0, qIdx) : clean);
  const low: string = base.toLowerCase();
  if (low.indexOf('hdslb.com') >= 0 && (low.endsWith('.jpg') || low.endsWith('.jpeg') || low.endsWith('.png') || low.endsWith('.webp'))) {
    return base + '@480w_300h_1c.jpg';
  }
  return clean;
}

export function formatWidgetViewCount(n: number): string {
  if (!Number.isFinite(n) || n <= 0) {
    return '';
  }
  if (n >= 100000000) {
    return (n / 100000000).toFixed(1).replace(/\.0$/, '') + '亿';
  }
  if (n >= 10000) {
    return (n / 10000).toFixed(1).replace(/\.0$/, '') + '万';
  }
  return String(Math.floor(n));
}

export function formatWidgetDuration(sec: number): string {
  if (!Number.isFinite(sec) || sec <= 0) {
    return '';
  }
  const total: number = Math.floor(sec);
  const h: number = Math.floor(total / 3600);
  const m: number = Math.floor((total % 3600) / 60);
  const s: number = total % 60;
  const mm: string = m < 10 ? ('0' + String(m)) : String(m);
  const ss: string = s < 10 ? ('0' + String(s)) : String(s);
  if (h > 0) {
    return String(h) + ':' + mm + ':' + ss;
  }
  return mm + ':' + ss;
}

export function formatWidgetUpdatedTime(tsMs: number): string {
  if (!Number.isFinite(tsMs) || tsMs <= 0) {
    return '';
  }
  const d: Date = new Date(tsMs);
  const hh: string = d.getHours() < 10 ? ('0' + String(d.getHours())) : String(d.getHours());
  const mm: string = d.getMinutes() < 10 ? ('0' + String(d.getMinutes())) : String(d.getMinutes());
  return hh + ':' + mm;
}

function asRec(v: Object | undefined | null): Record<string, Object> | null {
  if (v === null || v === undefined || typeof v !== 'object' || Array.isArray(v)) {
    return null;
  }
  return v as Record<string, Object>;
}

function readStr(rec: Record<string, Object> | null, key: string): string {
  if (rec === null) {
    return '';
  }
  const v: Object | undefined = rec[key];
  return typeof v === 'string' ? v.trim() : '';
}

function readNum(rec: Record<string, Object> | null, key: string): number {
  if (rec === null) {
    return 0;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  if (typeof v === 'string' && /^\d+$/.test(v.trim())) {
    const n: number = Number(v.trim());
    return Number.isFinite(n) ? Math.floor(n) : 0;
  }
  return 0;
}

export function createEmptyWidgetSnapshot(sourceMode: WidgetDataSource = WIDGET_DATA_SOURCE_DEFAULT): WidgetSnapshot {
  return {
    version: WIDGET_SNAPSHOT_VERSION,
    updatedAtMs: 0,
    sourceMode: sourceMode,
    videos: [],
    hotItems: []
  };
}

export function sanitizeWidgetVideo(raw: Object | undefined | null): WidgetVideoItem | null {
  const rec: Record<string, Object> | null = asRec(raw);
  if (rec === null) {
    return null;
  }
  const bvid: string = readStr(rec, 'bvid');
  const title: string = readStr(rec, 'title');
  if (bvid === '' || !/^BV1[0-9A-Za-z]{9}$/i.test(bvid) || title === '') {
    return null;
  }
  const aid: number = Math.max(0, readNum(rec, 'aid'));
  const cid: number = Math.max(0, readNum(rec, 'cid'));
  const ownerName: string = readStr(rec, 'ownerName');
  const coverUrl: string = normalizeWidgetCoverUrl(readStr(rec, 'coverUrl'));
  const viewCount: number = Math.max(0, readNum(rec, 'viewCount'));
  const durationSec: number = Math.max(0, readNum(rec, 'durationSec'));
  const badge: string = readStr(rec, 'badge');
  return {
    bvid: 'BV1' + bvid.substring(3),
    aid: aid,
    cid: cid,
    title: title,
    ownerName: ownerName !== '' ? ownerName : 'UP主',
    coverUrl: coverUrl,
    viewCount: viewCount,
    durationSec: durationSec,
    badge: badge
  };
}

export function sanitizeWidgetHotItem(raw: Object | undefined | null): WidgetHotItem | null {
  const rec: Record<string, Object> | null = asRec(raw);
  if (rec === null) {
    return null;
  }
  const keyword: string = readStr(rec, 'keyword');
  const showName: string = readStr(rec, 'showName');
  const effectiveKeyword: string = keyword !== '' ? keyword : showName;
  const effectiveShow: string = showName !== '' ? showName : keyword;
  if (effectiveKeyword === '') {
    return null;
  }
  return {
    keyword: effectiveKeyword,
    showName: effectiveShow,
    badge: readStr(rec, 'badge')
  };
}

export function sanitizeWidgetSnapshot(rawText: string): WidgetSnapshot {
  if (rawText.trim() === '') {
    return createEmptyWidgetSnapshot();
  }
  try {
    const parsed: Record<string, Object> | null = asRec(JSON.parse(rawText) as Object);
    if (parsed === null) {
      return createEmptyWidgetSnapshot();
    }
    const sourceMode: WidgetDataSource = normalizeWidgetDataSource(readStr(parsed, 'sourceMode'));
    const updatedAtMs: number = Math.max(0, readNum(parsed, 'updatedAtMs'));
    const videos: WidgetVideoItem[] = [];
    const seenBv: Set<string> = new Set<string>();
    const rawVideos: Object | undefined = parsed['videos'];
    if (Array.isArray(rawVideos)) {
      const arr: Object[] = rawVideos as Object[];
      for (let i = 0; i < arr.length && videos.length < WIDGET_MAX_POOL_VIDEOS; i++) {
        const item: WidgetVideoItem | null = sanitizeWidgetVideo(arr[i]);
        if (item !== null && !seenBv.has(item.bvid)) {
          seenBv.add(item.bvid);
          videos.push(item);
        }
      }
    }
    const hotItems: WidgetHotItem[] = [];
    const seenHot: Set<string> = new Set<string>();
    const rawHots: Object | undefined = parsed['hotItems'];
    if (Array.isArray(rawHots)) {
      const arr: Object[] = rawHots as Object[];
      for (let i = 0; i < arr.length && hotItems.length < WIDGET_MAX_HOT_ITEMS; i++) {
        const item: WidgetHotItem | null = sanitizeWidgetHotItem(arr[i]);
        if (item !== null && !seenHot.has(item.keyword)) {
          seenHot.add(item.keyword);
          hotItems.push(item);
        }
      }
    }
    return {
      version: WIDGET_SNAPSHOT_VERSION,
      updatedAtMs: updatedAtMs,
      sourceMode: sourceMode,
      videos: videos,
      hotItems: hotItems
    };
  } catch (_e) {
    return createEmptyWidgetSnapshot();
  }
}

export function parseBiliPopularForWidget(jsonText: string, limit: number = WIDGET_MAX_POOL_VIDEOS): WidgetVideoItem[] {
  if (jsonText.trim() === '') {
    return [];
  }
  const cap: number = Math.max(1, Math.min(WIDGET_MAX_POOL_VIDEOS, Math.floor(limit)));
  try {
    const root: Record<string, Object> | null = asRec(JSON.parse(jsonText) as Object);
    if (root === null) {
      return [];
    }
    const code: number = readNum(root, 'code');
    if (code !== 0) {
      return [];
    }
    const data: Record<string, Object> | null = asRec(root['data']);
    const listObj: Object | undefined = data !== null ? (data['list'] ?? data['item']) : undefined;
    if (!Array.isArray(listObj)) {
      return [];
    }
    const list: Object[] = listObj as Object[];
    const out: WidgetVideoItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < list.length && out.length < cap; i++) {
      const item: Record<string, Object> | null = asRec(list[i]);
      if (item === null) {
        continue;
      }
      const bvidRaw: string = readStr(item, 'bvid');
      const title: string = readStr(item, 'title');
      if (bvidRaw === '' || !/^BV1[0-9A-Za-z]{9}$/i.test(bvidRaw) || title === '') {
        continue;
      }
      const bvid: string = 'BV1' + bvidRaw.substring(3);
      if (seen.has(bvid)) {
        continue;
      }
      const owner: Record<string, Object> | null = asRec(item['owner']);
      const stat: Record<string, Object> | null = asRec(item['stat']);
      const rcmdReason: Record<string, Object> | null = asRec(item['rcmd_reason']);
      const ownerName: string = readStr(owner, 'name');
      const pic: string = normalizeWidgetCoverUrl(readStr(item, 'pic'));
      const viewCount: number = readNum(stat, 'view');
      const durationSec: number = readNum(item, 'duration');
      const reasonText: string = readStr(rcmdReason, 'content');
      const tname: string = readStr(item, 'tname');
      seen.add(bvid);
      out.push({
        bvid: bvid,
        aid: readNum(item, 'aid'),
        cid: readNum(item, 'cid'),
        title: title,
        ownerName: ownerName !== '' ? ownerName : 'UP主',
        coverUrl: pic,
        viewCount: viewCount,
        durationSec: durationSec,
        badge: reasonText !== '' ? reasonText : tname
      });
    }
    return out;
  } catch (_e) {
    return [];
  }
}

export function parseBiliHotSearchForWidget(jsonText: string, limit: number = WIDGET_MAX_HOT_ITEMS): WidgetHotItem[] {
  if (jsonText.trim() === '') {
    return [];
  }
  const cap: number = Math.max(1, Math.min(WIDGET_MAX_HOT_ITEMS, Math.floor(limit)));
  try {
    const root: Record<string, Object> | null = asRec(JSON.parse(jsonText) as Object);
    if (root === null) {
      return [];
    }
    let listObj: Object | undefined = root['list'];
    const data: Record<string, Object> | null = asRec(root['data']);
    if (!Array.isArray(listObj) && data !== null) {
      const trending: Record<string, Object> | null = asRec(data['trending']);
      listObj = trending !== null && Array.isArray(trending['list']) ? trending['list'] : data['list'];
    }
    if (!Array.isArray(listObj)) {
      return [];
    }
    const list: Object[] = listObj as Object[];
    const out: WidgetHotItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < list.length && out.length < cap; i++) {
      const item: Record<string, Object> | null = asRec(list[i]);
      if (item === null) {
        continue;
      }
      // 跳过商业推广或直播广告热搜项
      const isCommercial: Object | undefined = item['is_commercial'];
      if (isCommercial === true || isCommercial === '1' || isCommercial === 1) {
        continue;
      }
      const keyword: string = readStr(item, 'keyword');
      const showName: string = readStr(item, 'show_name');
      const finalKw: string = keyword !== '' ? keyword : showName;
      const finalShow: string = showName !== '' ? showName : keyword;
      if (finalKw === '' || seen.has(finalKw)) {
        continue;
      }
      const iconUrl: string = readStr(item, 'icon').toLowerCase();
      let badge: string = '';
      if (iconUrl.indexOf('hot') >= 0) {
        badge = '热';
      } else if (iconUrl.indexOf('new') >= 0) {
        badge = '新';
      } else if (out.length < 2) {
        badge = '热';
      }
      seen.add(finalKw);
      out.push({
        keyword: finalKw,
        showName: finalShow,
        badge: badge
      });
    }
    return out;
  } catch (_e) {
    return [];
  }
}

export function selectWidgetVideosForOffset(
  pool: WidgetVideoItem[],
  offset: number,
  count: number
): WidgetVideoItem[] {
  if (pool.length === 0 || count <= 0) {
    return [];
  }
  const safeCount: number = Math.min(count, pool.length);
  const start: number = ((Math.floor(offset) % pool.length) + pool.length) % pool.length;
  const out: WidgetVideoItem[] = [];
  for (let i = 0; i < safeCount; i++) {
    out.push(pool[(start + i) % pool.length]);
  }
  return out;
}

export function advanceWidgetPageOffset(currentOffset: number, poolLength: number, step: number): number {
  if (poolLength <= 0) {
    return 0;
  }
  const safeStep: number = Math.max(1, Math.floor(step));
  const base: number = ((Math.floor(currentOffset) % poolLength) + poolLength) % poolLength;
  return (base + safeStep) % poolLength;
}

export function buildRcmdCardPayload(
  dimension: string,
  videos: WidgetVideoItem[],
  coverKeyByBvid: Record<string, string>,
  updatedAtMs: number,
  refreshing: boolean,
  sourceMode: WidgetDataSource
): Record<string, Object> {
  const normDim: string = normalizeWidgetDimension(dimension, WIDGET_DIM_2X4);
  const payload: Record<string, Object> = {};
  payload['dimension'] = normDim;
  payload['hasData'] = videos.length > 0;
  payload['refreshing'] = refreshing;
  payload['updatedText'] = formatWidgetUpdatedTime(updatedAtMs);
  payload['sourceLabel'] = widgetDataSourceBadge(sourceMode);

  for (let i = 0; i < 3; i++) {
    const prefix: string = 'v' + String(i);
    const v: WidgetVideoItem | undefined = i < videos.length ? videos[i] : undefined;
    if (v !== undefined) {
      const ck: string = coverKeyByBvid[v.bvid] ?? '';
      payload[prefix + 'Title'] = v.title;
      payload[prefix + 'Up'] = v.ownerName;
      payload[prefix + 'View'] = formatWidgetViewCount(v.viewCount);
      payload[prefix + 'Dur'] = formatWidgetDuration(v.durationSec);
      payload[prefix + 'Bvid'] = v.bvid;
      payload[prefix + 'Aid'] = v.aid;
      payload[prefix + 'Cid'] = v.cid;
      payload[prefix + 'Badge'] = v.badge;
      payload[prefix + 'CoverKey'] = ck;
      payload[prefix + 'HasCover'] = ck !== '';
    } else {
      payload[prefix + 'Title'] = '';
      payload[prefix + 'Up'] = '';
      payload[prefix + 'View'] = '';
      payload[prefix + 'Dur'] = '';
      payload[prefix + 'Bvid'] = '';
      payload[prefix + 'Aid'] = 0;
      payload[prefix + 'Cid'] = 0;
      payload[prefix + 'Badge'] = '';
      payload[prefix + 'CoverKey'] = '';
      payload[prefix + 'HasCover'] = false;
    }
  }
  return payload;
}

export function buildQuickCardPayload(
  dimension: string,
  hotItems: WidgetHotItem[],
  updatedAtMs: number,
  refreshing: boolean
): Record<string, Object> {
  const normDim: string = normalizeWidgetDimension(dimension, WIDGET_DIM_2X4);
  const payload: Record<string, Object> = {};
  payload['dimension'] = normDim === WIDGET_DIM_2X2 ? WIDGET_DIM_2X2 : WIDGET_DIM_2X4;
  payload['hasHot'] = hotItems.length > 0;
  payload['refreshing'] = refreshing;
  payload['updatedText'] = formatWidgetUpdatedTime(updatedAtMs);

  for (let i = 0; i < 4; i++) {
    const prefix: string = 'h' + String(i);
    const h: WidgetHotItem | undefined = i < hotItems.length ? hotItems[i] : undefined;
    if (h !== undefined) {
      payload[prefix + 'Keyword'] = h.keyword;
      payload[prefix + 'Show'] = h.showName;
      payload[prefix + 'Badge'] = h.badge;
    } else {
      payload[prefix + 'Keyword'] = '';
      payload[prefix + 'Show'] = '';
      payload[prefix + 'Badge'] = '';
    }
  }
  return payload;
}

export function parseWidgetRouterParamsFromWant(
  wantParams: Record<string, Object> | undefined | null,
  seq: number = 1,
  nowMs: number = Date.now()
): WidgetRouterAction | null {
  if (wantParams === null || wantParams === undefined) {
    return null;
  }
  let parsedObj: Record<string, Object> | null = null;
  const rawParams: Object | undefined = wantParams['params'];
  if (typeof rawParams === 'string' && rawParams.trim() !== '') {
    try {
      parsedObj = asRec(JSON.parse(rawParams) as Object);
    } catch (_e) {
      parsedObj = null;
    }
  } else {
    parsedObj = asRec(rawParams);
  }
  if (parsedObj === null) {
    parsedObj = wantParams;
  }
  const action: string = readStr(parsedObj, 'widgetAction');
  if (action === '') {
    return null;
  }
  const validActions: string[] = [
    WIDGET_ACTION_VIDEO,
    WIDGET_ACTION_SEARCH,
    WIDGET_ACTION_TAB_HOME,
    WIDGET_ACTION_TAB_DYNAMIC,
    WIDGET_ACTION_WATCH_LATER,
    WIDGET_ACTION_HISTORY,
    WIDGET_ACTION_FAVORITES
  ];
  if (validActions.indexOf(action) < 0) {
    return null;
  }
  const bvidRaw: string = readStr(parsedObj, 'bvid');
  const bvid: string = /^BV1[0-9A-Za-z]{9}$/i.test(bvidRaw) ? ('BV1' + bvidRaw.substring(3)) : '';
  if (action === WIDGET_ACTION_VIDEO && bvid === '') {
    return {
      seq: seq,
      ts: nowMs,
      action: WIDGET_ACTION_TAB_HOME,
      bvid: '',
      aid: 0,
      cid: 0,
      title: '',
      ownerName: '',
      keyword: ''
    };
  }
  return {
    seq: seq,
    ts: nowMs,
    action: action,
    bvid: bvid,
    aid: Math.max(0, readNum(parsedObj, 'aid')),
    cid: Math.max(0, readNum(parsedObj, 'cid')),
    title: readStr(parsedObj, 'title'),
    ownerName: readStr(parsedObj, 'ownerName'),
    keyword: readStr(parsedObj, 'keyword')
  };
}

export function parseWidgetFormEventMessage(message: string): WidgetMessageCommand | null {
  if (message.trim() === '') {
    return null;
  }
  try {
    const rec: Record<string, Object> | null = asRec(JSON.parse(message) as Object);
    if (rec === null) {
      return null;
    }
    const nestedParams: Record<string, Object> | null = asRec(rec['params']);
    // 鸿蒙 Form Kit 序列化 postCardAction(action:'message') 时会在顶层追加 "action":"message" 覆盖同名 params.action，
    // 因此优先读取非保留字段 widgetEvent 与嵌套 params.widgetEvent / params.action
    const candidates: string[] = [
      readStr(rec, 'widgetEvent'),
      readStr(nestedParams, 'widgetEvent'),
      readStr(nestedParams, 'action'),
      readStr(rec, 'action')
    ];
    for (let i = 0; i < candidates.length; i++) {
      const action: string = candidates[i];
      if (
        action === WIDGET_MSG_NEXT_RCMD ||
        action === WIDGET_MSG_REFRESH_RCMD ||
        action === WIDGET_MSG_REFRESH_HOT
      ) {
        return { action: action };
      }
    }
    return null;
  } catch (_e) {
    return null;
  }
}

export function isWidgetSnapshotStale(updatedAtMs: number, nowMs: number, ttlMs: number = WIDGET_STALE_TTL_MS): boolean {
  if (!Number.isFinite(updatedAtMs) || updatedAtMs <= 0) {
    return true;
  }
  return (nowMs - updatedAtMs) >= ttlMs;
}
