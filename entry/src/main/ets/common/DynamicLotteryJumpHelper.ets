import { CommentJumpLink } from './Types';

export interface DynamicPostComposeAction {
  reloadActiveFeed: boolean;
  invalidateAllFeedCache: boolean;
  invalidateSelfFeedCache: boolean;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function safeDecode(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

function isPositiveNumericId(raw: string): boolean {
  const clean: string = raw.trim();
  if (!/^\d+$/.test(clean)) {
    return false;
  }
  for (let i = 0; i < clean.length; i++) {
    if (clean.charAt(i) !== '0') {
      return true;
    }
  }
  return false;
}

/** 去除常见零宽不可见字符（如 B 站部分互动抽奖节点前导 \u200b）用于展示标题，不破坏原文 key 匹配 */
export function stripZeroWidthChars(raw: string): string {
  if (raw === '') {
    return '';
  }
  return raw.replace(/[\u200b-\u200d\ufeff]/g, '');
}

/** 判断动态/图文富文本节点是否为 B 站「互动抽奖」节点 */
export function isLotteryRichNodeType(nodeType: string, node?: Record<string, Object> | null): boolean {
  const up: string = nodeType.trim().toUpperCase();
  if (up === 'RICH_TEXT_NODE_TYPE_LOTTERY' || up === 'LOTTERY') {
    return true;
  }
  if (node !== undefined && node !== null && asObj(node['lottery']) !== null) {
    return true;
  }
  return false;
}

/** 从动态/原动态的 basic.jump_url 或 major.opus.jump_url 中兜底提取纯数字动态/图文 ID */
export function extractDynamicIdFromJumpUrl(rawUrl: string): string {
  const clean: string = rawUrl.trim();
  if (clean === '') {
    return '';
  }
  const m: RegExpMatchArray | null =
    clean.match(/^bilibili:\/\/(?:following\/detail|dynamic|opus\/detail)\/(\d+)(?:\.html?|\/|\?|#|$)/i) ??
    clean.match(/(?:^|\/)opus\/(\d+)(?:\.html?|\/|\?|#|$)/i) ??
    clean.match(/(?:^|\/)h5\/dynamic\/detail\/(\d+)(?:\.html?|\/|\?|#|$)/i) ??
    clean.match(/(?:t\.bilibili\.com|(?:m|www)\.bilibili\.com\/dynamic)\/(\d+)(?:\.html?|\/|\?|#|$)/i);
  if (m !== null && m.length > 1 && isPositiveNumericId(m[1])) {
    return m[1].trim();
  }
  return '';
}

function hasStrictBiliHost(rawUrl: string): boolean {
  const m: RegExpExecArray | null = /^https?:\/\/([^\/?#]+)/i.exec(rawUrl.trim());
  if (m === null || m[1] === undefined) {
    return false;
  }
  const auth: string = m[1];
  if (auth.indexOf('@') >= 0 || auth.indexOf('\\') >= 0) {
    return false;
  }
  const colon: number = auth.indexOf(':');
  const host: string = (colon >= 0 ? auth.substring(0, colon) : auth).toLowerCase();
  return host === 'bilibili.com' || host.endsWith('.bilibili.com');
}

/** 判断 URL 是否为 B 站互动抽奖 / 预约抽奖 / 充电抽奖 H5 或原生 Scheme 链接 */
export function isBiliLotteryH5Url(rawUrl: string): boolean {
  const clean: string = rawUrl.trim();
  if (clean === '') {
    return false;
  }
  let pathEnd: number = clean.length;
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0 && qIdx < pathEnd) {
    pathEnd = qIdx;
  }
  const hIdx: number = clean.indexOf('#');
  if (hIdx >= 0 && hIdx < pathEnd) {
    pathEnd = hIdx;
  }
  const low: string = clean.substring(0, pathEnd).toLowerCase();
  if (/^bilibili:\/\/(?:upower_)?lottery(?:\/|$)/i.test(low)) {
    return true;
  }
  const withScheme: string = /^https?:\/\//i.test(clean) ? clean : ('https://' + clean);
  if (!hasStrictBiliHost(withScheme)) {
    return false;
  }
  return low.indexOf('/h5/lottery') >= 0 ||
    low.indexOf('/lottery/h5/') >= 0 ||
    low.indexOf('/opus-lottery/') >= 0 ||
    low.indexOf('/h5/upower/lottery') >= 0 ||
    low.indexOf('/charge/h5/lottery') >= 0;
}

function appendQuerySegment(qs: string, out: Record<string, string>): void {
  if (qs === '') {
    return;
  }
  const pairs: string[] = qs.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair === '') {
      continue;
    }
    const eq: number = pair.indexOf('=');
    const rawKey: string = eq >= 0 ? pair.substring(0, eq) : pair;
    const rawVal: string = eq >= 0 ? pair.substring(eq + 1) : '';
    const key: string = safeDecode(rawKey).trim().toLowerCase();
    if (key !== '' && out[key] === undefined) {
      out[key] = safeDecode(rawVal).trim();
    }
  }
}

/** 合并提取 URL 普通 query 与 hash 路由内 query（兼容 t.bilibili.com/lottery/h5/index/#/result?business_id=...） */
export function extractMergedUrlParams(rawUrl: string): Record<string, string> {
  const out: Record<string, string> = {};
  const clean: string = rawUrl.trim();
  if (clean === '') {
    return out;
  }
  const hashIdx: number = clean.indexOf('#');
  const beforeHash: string = hashIdx >= 0 ? clean.substring(0, hashIdx) : clean;
  const afterHash: string = hashIdx >= 0 ? clean.substring(hashIdx + 1) : '';
  const q1: number = beforeHash.indexOf('?');
  if (q1 >= 0) {
    appendQuerySegment(beforeHash.substring(q1 + 1), out);
  }
  const q2: number = afterHash.indexOf('?');
  if (q2 >= 0) {
    appendQuerySegment(afterHash.substring(q2 + 1), out);
  }
  return out;
}

/** 构造 B 站官方互动抽奖 H5 标准地址（lottery_notice 强依赖 business_id + business_type；默认 show_detail=0 直达奖品与参与按钮） */
export function buildLotteryH5Url(
  businessId: string,
  businessType: string = '1',
  lotteryId: string = ''
): string {
  const cleanBizId: string = businessId.trim();
  if (!isPositiveNumericId(cleanBizId)) {
    return '';
  }
  const cleanType: string = isPositiveNumericId(businessType) ? businessType.trim() : '1';
  const cleanLotId: string = isPositiveNumericId(lotteryId) ? lotteryId.trim() : '';
  let url: string = 'https://www.bilibili.com/h5/lottery/result?business_id=' + cleanBizId +
    '&business_type=' + cleanType;
  if (cleanLotId !== '') {
    url += '&lottery_id=' + cleanLotId;
  }
  if (cleanType === '1') {
    url += '&show_detail=0';
  }
  return url + '&isWeb=1';
}

/**
 * 规范化 B 站抽奖 H5 地址：
 * - 统一补全 https:// 协议头；
 * - 将旧版 t.bilibili.com/lottery/h5/index/#/result?... 及 bilibili://lottery... 归一为新版移动 H5 地址；
 * - 保留已有 business_id / business_type / lottery_id，必要时使用宿主/原动态 ID 兜底补齐。
 */
export function normalizeLotteryH5Url(
  rawUrl: string,
  fallbackBusinessId: string = '',
  fallbackLotteryId: string = ''
): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed === '') {
    return buildLotteryH5Url(fallbackBusinessId, '1', fallbackLotteryId);
  }
  const params: Record<string, string> = extractMergedUrlParams(trimmed);
  const rawBizId: string = params['business_id'] !== undefined && params['business_id'] !== ''
    ? params['business_id']
    : (params['dyn_id'] !== undefined && params['dyn_id'] !== '' ? params['dyn_id'] : '');
  const bizId: string = isPositiveNumericId(rawBizId)
    ? rawBizId.trim()
    : (isPositiveNumericId(fallbackBusinessId) ? fallbackBusinessId.trim() : '');
  const bizType: string = params['business_type'] !== undefined && isPositiveNumericId(params['business_type'])
    ? params['business_type'].trim()
    : '1';
  const rawLotId: string = params['lottery_id'] !== undefined ? params['lottery_id'] : '';
  const lotId: string = isPositiveNumericId(rawLotId)
    ? rawLotId.trim()
    : (isPositiveNumericId(fallbackLotteryId) ? fallbackLotteryId.trim() : '');

  let normalized: string = trimmed;
  if (normalized.startsWith('//')) {
    normalized = 'https:' + normalized;
  } else if (/^http:\/\//i.test(normalized)) {
    normalized = 'https://' + normalized.substring(7);
  } else if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(normalized)) {
    normalized = 'https://' + normalized;
  }

  const low: string = normalized.toLowerCase();
  const isLegacyOrScheme: boolean =
    low.startsWith('bilibili://') ||
    low.indexOf('/lottery/h5/') >= 0;
  if (isLegacyOrScheme) {
    const built: string = buildLotteryH5Url(bizId, bizType, lotId);
    if (built !== '') {
      return built;
    }
    return low.startsWith('https://') ? normalized : '';
  }

  if (low.indexOf('/h5/lottery/result') >= 0) {
    if (!isPositiveNumericId(rawBizId) && bizId !== '') {
      return buildLotteryH5Url(bizId, bizType, lotId);
    }
    let outUrl: string = normalized;
    if (bizType === '1' && low.indexOf('show_detail=') < 0 && low.indexOf('showdetail=') < 0) {
      outUrl += (outUrl.indexOf('?') >= 0 ? '&show_detail=0' : '?show_detail=0');
    }
    if (low.indexOf('isweb=') < 0) {
      outUrl += (outUrl.indexOf('?') >= 0 ? '&isWeb=1' : '?isWeb=1');
    }
    return outUrl;
  }

  if (isBiliLotteryH5Url(normalized)) {
    return normalized;
  }
  return buildLotteryH5Url(bizId, bizType, lotId);
}

/**
 * 将 B 站 `RICH_TEXT_NODE_TYPE_LOTTERY` 富文本节点构造为可点击的站内互动抽奖链接：
 * - 保留原始含零宽字符（如 `\u200b互动抽奖`）的 `key` 以精确命中 `desc.text` 子串；
 * - 清洗零宽字符生成干净展示标题 `title`（默认「互动抽奖」）；
 * - 转发动态的抽奖必须绑定原动态 ID（`targetBusinessId`）作为 `business_id`，避免误绑转发壳 ID；
 * - 通过 `matchOccurrence` 精确绑定节点出现序号，防止正文中普通「互动抽奖」字样串链。
 */
export function buildLotteryJumpLink(
  node: Record<string, Object>,
  targetBusinessId: string = '',
  matchOccurrence?: number
): CommentJumpLink | null {
  const rawOrigText: string = asStr(node['orig_text']);
  const rawNodeText: string = asStr(node['text']);
  const keyOrig: string = rawOrigText.trim();
  const keyText: string = rawNodeText.trim();
  const key: string = keyOrig !== '' ? keyOrig : (keyText !== '' ? keyText : '互动抽奖');

  const cleanNodeTitle: string = stripZeroWidthChars(rawNodeText).trim();
  const cleanOrigTitle: string = stripZeroWidthChars(rawOrigText).trim();
  const title: string = cleanNodeTitle !== '' ? cleanNodeTitle : (cleanOrigTitle !== '' ? cleanOrigTitle : '互动抽奖');

  const lotteryObj: Record<string, Object> | null = asObj(node['lottery']);
  const rawRid: string = asStr(node['rid']).trim();
  const objLotId: string = lotteryObj !== null ? asStr(lotteryObj['lottery_id']).trim() : '';
  const lotteryId: string = isPositiveNumericId(rawRid)
    ? rawRid
    : (isPositiveNumericId(objLotId) ? objLotId : '');

  const rawJump: string = asStr(node['jump_url']).trim();
  const url: string = normalizeLotteryH5Url(rawJump, targetBusinessId, lotteryId);
  if (url === '') {
    return null;
  }
  return {
    key: key,
    title: title,
    url: url,
    kind: 'lottery',
    matchOccurrence: (matchOccurrence !== undefined && matchOccurrence >= 0) ? matchOccurrence : undefined
  };
}

export function hasLotteryJumpLink(links: CommentJumpLink[] | undefined): boolean {
  if (links === undefined || links.length === 0) {
    return false;
  }
  for (let i = 0; i < links.length; i++) {
    if (links[i].kind === 'lottery') {
      return true;
    }
  }
  return false;
}

/**
 * 动态页发动态 / 转发动态成功后的缓存与刷新裁决：
 * - 转发动态成功后保留当前浏览位置与已加载分页，绝不重载跳回动态首页顶部（转发数已原地局部 patch）；
 *   仅按需失效非当前激活的「全部动态」与「本人 UP 动态」缓存，避免后续切换过去看不到刚发的转发；
 * - 发布新动态时，仅当当前正处于「全部动态」或本人 UP 页才重载当前流，否则停留在当前 UP 并失效后台缓存。
 */
export function resolveDynamicPostComposeAction(
  isRepost: boolean,
  selectedMid: number,
  selfMid: number
): DynamicPostComposeAction {
  const safeSelected: number = Number.isFinite(selectedMid) && selectedMid > 0 ? Math.floor(selectedMid) : 0;
  const safeSelf: number = Number.isFinite(selfMid) && selfMid > 0 ? Math.floor(selfMid) : 0;
  if (isRepost) {
    return {
      reloadActiveFeed: false,
      invalidateAllFeedCache: safeSelected !== 0,
      invalidateSelfFeedCache: safeSelf > 0 && safeSelected !== safeSelf
    };
  }
  const activeShowsNewPost: boolean = safeSelected === 0 || (safeSelf > 0 && safeSelected === safeSelf);
  return {
    reloadActiveFeed: activeShowsNewPost,
    invalidateAllFeedCache: true,
    invalidateSelfFeedCache: safeSelf > 0
  };
}

/** 转发弹窗原动态预览文案兜底（转发一条转发动态且外层文案为空时回退展示原动态文案或标题） */
export function resolveRepostPreviewText(
  text: string,
  videoTitle: string,
  origText: string = '',
  origVideoTitle: string = ''
): string {
  const t1: string = text.trim();
  if (t1 !== '') {
    return t1;
  }
  const t2: string = videoTitle.trim();
  if (t2 !== '') {
    return t2;
  }
  const t3: string = origText.trim();
  if (t3 !== '') {
    return t3;
  }
  const t4: string = origVideoTitle.trim();
  if (t4 !== '') {
    return t4;
  }
  return '转发动态';
}
