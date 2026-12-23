import { ArticleDetailRouteParam, SearchArticleItem } from '../../common/Types';

/**
 * 专栏（文章）搜索纯逻辑规则与响应解析器（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一管理 B 站 `/x/web-interface/wbi/search/type?search_type=article` 的排序/分区白名单；
 * - 解析搜索结果条目（HTML 高亮清洗、BFS 封面补全、字段容错、cv/opus 识别）；
 * - 检测 B 站搜索静默限频（code=0 但缺 numResults/result 或返回 v_voucher），防止误判为「暂无相关专栏」；
 * - 提供分页去重合并、页签切换自动补拉决策、下拉数量文案及 `ArticleDetailRouteParam` 构造。
 */

export const SEARCH_ARTICLE_ORDER_DEFAULT: string = 'totalrank';
export const SEARCH_ARTICLE_CATEGORY_DEFAULT: number = 0;
export const SEARCH_ARTICLE_PAGE_SIZE: number = 20;

export interface SearchArticleOrderOption {
  id: string;
  label: string;
}

export interface SearchArticleCategoryOption {
  id: number;
  label: string;
}

export const SEARCH_ARTICLE_ORDERS: SearchArticleOrderOption[] = [
  { id: 'totalrank', label: '综合' },
  { id: 'pubdate', label: '最新发布' },
  { id: 'click', label: '最多阅读' },
  { id: 'attention', label: '最多喜欢' },
  { id: 'scores', label: '最多评论' }
];

export const SEARCH_ARTICLE_CATEGORIES: SearchArticleCategoryOption[] = [
  { id: 0, label: '全部分区' },
  { id: 17, label: '科技' },
  { id: 1, label: '游戏' },
  { id: 2, label: '动画' },
  { id: 28, label: '影视' },
  { id: 3, label: '生活' },
  { id: 29, label: '兴趣' },
  { id: 16, label: '轻小说' },
  { id: 41, label: '笔记' }
];

function asRecord(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asText(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function asNonNegInt(v: Object | undefined | null): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v > 0 ? Math.floor(v) : 0;
  }
  if (typeof v === 'string') {
    const trimmed: string = v.trim();
    if (trimmed !== '') {
      const n: number = Number(trimmed);
      if (Number.isFinite(n)) {
        return n > 0 ? Math.floor(n) : 0;
      }
    }
  }
  return 0;
}

/** 规范化专栏搜索排序键，非法值回落综合排序 `totalrank` */
export function normalizeSearchArticleOrder(raw: string): string {
  const clean: string = raw.trim();
  for (let i = 0; i < SEARCH_ARTICLE_ORDERS.length; i++) {
    if (SEARCH_ARTICLE_ORDERS[i].id === clean) {
      return clean;
    }
  }
  return SEARCH_ARTICLE_ORDER_DEFAULT;
}

/** 规范化专栏搜索分区 ID，非法值回落全部分区 `0` */
export function normalizeSearchArticleCategoryId(raw: number): number {
  if (!Number.isFinite(raw)) {
    return SEARCH_ARTICLE_CATEGORY_DEFAULT;
  }
  const clean: number = Math.floor(raw);
  for (let i = 0; i < SEARCH_ARTICLE_CATEGORIES.length; i++) {
    if (SEARCH_ARTICLE_CATEGORIES[i].id === clean) {
      return clean;
    }
  }
  return SEARCH_ARTICLE_CATEGORY_DEFAULT;
}

/** 剥离搜索结果中的 `<em class="keyword">` 等 HTML 标签与常见实体转义 */
export function stripSearchArticleHtml(raw: string): string {
  if (raw === '') {
    return '';
  }
  return raw
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/\s+/g, ' ')
    .trim();
}

/** 规范化专栏封面链接（补全 `https:`，并为非动图 BFS 链接按需附加缩略图后缀） */
export function normalizeSearchArticleImageUrl(raw: string, widthPx: number = 480): string {
  let u: string = raw.trim();
  if (u === '') {
    return '';
  }
  if (u.startsWith('//')) {
    u = 'https:' + u;
  } else if (u.startsWith('http://')) {
    u = 'https://' + u.substring(7);
  }
  if (
    widthPx > 0 &&
    u.indexOf('@') < 0 &&
    u.indexOf('?') < 0 &&
    u.indexOf('#') < 0 &&
    !u.toLowerCase().endsWith('.gif') &&
    (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0)
  ) {
    u = u + '@' + String(Math.floor(widthPx)) + 'w.webp';
  }
  return u;
}

/** 从单条 B 站 `search_type=article` JSON 对象解析 `SearchArticleItem` */
export function parseSearchArticleItem(obj: Record<string, Object>): SearchArticleItem | null {
  const rawId: string = asText(obj['id']).replace(/^cv/i, '').trim();
  if (rawId === '' || rawId === '0') {
    return null;
  }
  if (!/^\d+$/.test(rawId)) {
    return null;
  }
  const titleClean: string = stripSearchArticleHtml(asText(obj['title']));
  const descRaw: string = asText(obj['desc']) !== '' ? asText(obj['desc']) : asText(obj['summary']);
  const summaryClean: string = stripSearchArticleHtml(descRaw.replace(/\[图片\]/g, ' '));

  let coverRaw: string = '';
  const imageUrls = obj['image_urls'];
  if (Array.isArray(imageUrls)) {
    for (let i = 0; i < imageUrls.length; i++) {
      const candidate: string = asText(imageUrls[i] as Object).trim();
      if (candidate !== '') {
        coverRaw = candidate;
        break;
      }
    }
  }
  if (coverRaw === '') {
    const origUrls = obj['origin_image_urls'];
    if (Array.isArray(origUrls)) {
      for (let i = 0; i < origUrls.length; i++) {
        const candidate: string = asText(origUrls[i] as Object).trim();
        if (candidate !== '') {
          coverRaw = candidate;
          break;
        }
      }
    }
  }
  if (coverRaw === '') {
    coverRaw = asText(obj['banner_url']).trim();
  }

  const catObj: Record<string, Object> | null = asRecord(obj['category']);
  let categoryName: string = stripSearchArticleHtml(asText(obj['category_name']));
  if (categoryName === '' && catObj !== null) {
    categoryName = stripSearchArticleHtml(asText(catObj['name']));
  }
  const categoryId: number = asNonNegInt(obj['category_id']) || (catObj !== null ? asNonNegInt(catObj['id']) : 0);

  const authObj: Record<string, Object> | null = asRecord(obj['author']);
  let authorName: string = '';
  if (authObj !== null) {
    authorName = stripSearchArticleHtml(asText(authObj['name']));
  } else {
    authorName = stripSearchArticleHtml(asText(obj['author']));
  }
  if (authorName === '') {
    authorName = stripSearchArticleHtml(asText(obj['up_name']));
  }
  if (authorName === '') {
    authorName = stripSearchArticleHtml(asText(obj['author_name']));
  }
  const authorMid: number = asNonNegInt(obj['mid']) ||
    (authObj !== null ? asNonNegInt(authObj['mid']) : 0) ||
    asNonNegInt(obj['author_mid']);

  const statsObj: Record<string, Object> | null = asRecord(obj['stats']);
  const viewCount: number = asNonNegInt(obj['view']) || (statsObj !== null ? asNonNegInt(statsObj['view']) : 0);
  const likeCount: number = asNonNegInt(obj['like']) || (statsObj !== null ? asNonNegInt(statsObj['like']) : 0);
  const replyCount: number = asNonNegInt(obj['reply']) || (statsObj !== null ? asNonNegInt(statsObj['reply']) : 0);
  const pubTime: number = asNonNegInt(obj['pub_time']) ||
    asNonNegInt(obj['pubdate']) ||
    asNonNegInt(obj['publish_time']);

  return {
    id: rawId,
    isOpus: rawId.length >= 12,
    title: titleClean !== '' ? titleClean : ('专栏 cv' + rawId),
    summary: summaryClean,
    cover: normalizeSearchArticleImageUrl(coverRaw, 480),
    categoryId: categoryId,
    categoryName: categoryName,
    authorMid: authorMid,
    authorName: authorName,
    viewCount: viewCount,
    likeCount: likeCount,
    replyCount: replyCount,
    pubTime: pubTime
  };
}

/**
 * 检测 B 站 `search_type=article` 是否命中静默风控限频：
 * - 正常空结果仍会返回 `numResults: 0` 或 `result: []`；
 * - 并发突刺触发风控时，服务端常返回 `code: 0` 但 `data.v_voucher` 非空，或 `numResults` 与 `result` 均缺失。
 */
export function isSearchArticleRateLimitedPayload(code: number, data: Record<string, Object> | null): boolean {
  if (code !== 0) {
    return false;
  }
  if (data === null) {
    return true;
  }
  const voucher: string = asText(data['v_voucher']).trim();
  if (voucher !== '') {
    return true;
  }
  const hasNumResults: boolean = data['numResults'] !== undefined && data['numResults'] !== null;
  const hasResultField: boolean = data['result'] !== undefined && data['result'] !== null;
  return !hasNumResults && !hasResultField;
}

/** 判断专栏搜索结果是否仍有下一页 */
export function detectSearchArticleHasMore(
  page: number,
  pageSize: number,
  rawCount: number,
  numPages: number,
  numResults: number
): boolean {
  if (rawCount <= 0) {
    return false;
  }
  const safePage: number = Math.max(1, Math.floor(page));
  const safeSize: number = Math.max(1, Math.floor(pageSize));
  if (numPages > 0) {
    return safePage < Math.floor(numPages);
  }
  if (numResults > 0) {
    return (safePage * safeSize) < Math.floor(numResults);
  }
  return rawCount >= safeSize;
}

/** 翻页去重合并专栏结果，防止 B 站动态排名漂移导致重复卡片或 LazyForEach 键冲突 */
export function mergeUniqueSearchArticles(
  existing: SearchArticleItem[],
  incoming: SearchArticleItem[]
): SearchArticleItem[] {
  if (incoming.length === 0) {
    return existing.slice();
  }
  const seen: Set<string> = new Set<string>();
  const out: SearchArticleItem[] = [];
  for (let i = 0; i < existing.length; i++) {
    const it: SearchArticleItem = existing[i];
    if (!seen.has(it.id)) {
      seen.add(it.id);
      out.push(it);
    }
  }
  for (let i = 0; i < incoming.length; i++) {
    const it: SearchArticleItem = incoming[i];
    if (!seen.has(it.id)) {
      seen.add(it.id);
      out.push(it);
    }
  }
  return out;
}

/** 构造跳转原生专栏阅读页（`article_detail`）的路由参数 */
export function buildSearchArticleDetailParam(item: SearchArticleItem): ArticleDetailRouteParam {
  return {
    id: item.id,
    isOpus: item.isOpus === true || item.id.length >= 12,
    title: item.title,
    cover: item.cover,
    authorName: item.authorName,
    authorMid: item.authorMid
  };
}

/** 格式化搜索分类下拉弹窗中「专栏」项的副标题文案 */
export function resolveSearchArticleTabDesc(
  loading: boolean,
  loaded: boolean,
  loadedCount: number,
  totalCount: number,
  errorMsg: string
): string {
  if (loading && loadedCount === 0) {
    return '';
  }
  if (loadedCount > 0) {
    if (totalCount > loadedCount && totalCount < 1000) {
      return '已加载 ' + String(loadedCount) + ' / ' + String(totalCount) + ' 篇专栏';
    }
    return '已加载 ' + String(loadedCount) + ' 篇专栏';
  }
  if (errorMsg !== '') {
    return '点击重试加载专栏';
  }
  if (!loaded) {
    return '切换查看相关专栏';
  }
  return '暂无相关专栏';
}

/** 判断切换至「专栏」页签时是否需要自动补拉或按最新筛选条件重载 */
export function shouldAutoLoadSearchArticlesOnTabSelect(
  searched: boolean,
  searchedKeyword: string,
  articlesLoaded: boolean,
  articleLoading: boolean,
  loadedKeyword: string,
  loadedOrder: string,
  loadedCategoryId: number,
  currentOrder: string,
  currentCategoryId: number
): boolean {
  const kw: string = searchedKeyword.trim();
  if (!searched || kw === '' || articleLoading) {
    return false;
  }
  if (!articlesLoaded) {
    return true;
  }
  return loadedKeyword !== kw ||
    normalizeSearchArticleOrder(loadedOrder) !== normalizeSearchArticleOrder(currentOrder) ||
    normalizeSearchArticleCategoryId(loadedCategoryId) !== normalizeSearchArticleCategoryId(currentCategoryId);
}

/** 构造专栏卡片底部互动统计文案（阅读 / 赞 / 评），自动跳过 0 项 */
export function formatSearchArticleStatsLine(
  viewCount: number,
  likeCount: number,
  replyCount: number,
  formatCount: (n: number) => string
): string {
  const parts: string[] = [];
  if (viewCount > 0) {
    parts.push('阅读 ' + formatCount(viewCount));
  }
  if (likeCount > 0) {
    parts.push('赞 ' + formatCount(likeCount));
  }
  if (replyCount > 0) {
    parts.push('评 ' + formatCount(replyCount));
  }
  return parts.join(' · ');
}
