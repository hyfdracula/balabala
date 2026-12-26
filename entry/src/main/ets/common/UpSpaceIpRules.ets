/**
 * UP 主个人空间 IP 属地解析、归一化与鉴权/限流决策纯逻辑模块。
 * - 零 HarmonyOS SDK 导入，可在运行期与 Node 单元测试中保持完全一致；
 * - 兼容 B 站 App 空间接口 (`/x/v2/space`) 的 `data.card.space_tag` / `data.card.space_tag_bottom`
 *   中 `type === 'location'` 标签及潜在直出 `ip_location` / `location` 字段；
 * - 统一清洗前缀与占位值，对外输出纯属地名（如 "浙江"、"中国香港"）与规范展示文案（如 "IP属地：浙江"）。
 */

export const UP_SPACE_IP_POSITIVE_CACHE_TTL_MS: number = 10 * 60 * 1000;
export const UP_SPACE_IP_EMPTY_CACHE_TTL_MS: number = 2 * 60 * 1000;
export const UP_SPACE_IP_RATE_LIMIT_BACKOFF_MS: number = 30 * 1000;

const RE_IP_PREFIX: RegExp = /^(?:ip\s*属地|ip|属地)\s*[:：]\s*/i;
const RE_HAS_IP_LABEL_PREFIX: RegExp = /^ip\s*属地(?:\s*[:：]|\s+)/i;
const RE_DIGITS_ONLY: RegExp = /^\d+$/;

function readObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function readStr(v: Object | undefined | null): string {
  if (typeof v === 'string') {
    return v.trim();
  }
  return '';
}

/**
 * 将 B 站原始属地文案归一化为纯净地区名（如 "IP属地：浙江" -> "浙江"）。
 * 过滤空串、纯数字、占位符与 "未知" 等无效值。
 */
export function normalizeSpaceIpLocation(raw: string | undefined | null): string {
  if (raw === undefined || raw === null) {
    return '';
  }
  let s: string = raw.trim();
  if (s === '') {
    return '';
  }
  while (RE_IP_PREFIX.test(s)) {
    const next: string = s.replace(RE_IP_PREFIX, '').trim();
    if (next === s) {
      break;
    }
    s = next;
  }
  if (s === '' || s === '-' || s === '--' || s === '未知') {
    return '';
  }
  const low: string = s.toLowerCase();
  if (low === 'null' || low === 'undefined' || low === 'nan' || low === 'unknown') {
    return '';
  }
  if (RE_DIGITS_ONLY.test(s)) {
    return '';
  }
  return s;
}

/** 格式化 UP 主空间资料区展示的 IP 属地文案（空值返回空串） */
export function formatUpSpaceIpLabel(ipLocation: string | undefined | null): string {
  const clean: string = normalizeSpaceIpLocation(ipLocation);
  return clean !== '' ? ('IP属地：' + clean) : '';
}

/** 按优先级合并主/备 IP 属地（均经清洗校验） */
export function mergeUpSpaceIpLocation(
  primary: string | undefined | null,
  fallback: string | undefined | null
): string {
  const p: string = normalizeSpaceIpLocation(primary);
  if (p !== '') {
    return p;
  }
  return normalizeSpaceIpLocation(fallback);
}

function extractLocationFromTagList(rawList: Object | undefined | null, requireLocationType: boolean): string {
  if (!Array.isArray(rawList)) {
    return '';
  }
  const arr: Object[] = rawList as Object[];
  for (let i = 0; i < arr.length; i++) {
    const tag: Record<string, Object> | null = readObj(arr[i]);
    if (tag === null) {
      continue;
    }
    const tagType: string = readStr(tag['type']).toLowerCase();
    const rawTitle: string = readStr(tag['title']) !== '' ? readStr(tag['title']) : readStr(tag['text']);
    if (rawTitle === '') {
      continue;
    }
    if (requireLocationType) {
      if (tagType === 'location') {
        const clean: string = normalizeSpaceIpLocation(rawTitle);
        if (clean !== '') {
          return clean;
        }
      }
    } else if (RE_HAS_IP_LABEL_PREFIX.test(rawTitle)) {
      const clean: string = normalizeSpaceIpLocation(rawTitle);
      if (clean !== '') {
        return clean;
      }
    }
  }
  return '';
}

/**
 * 从 UP 主资料 card 对象中提取纯地区名：
 * 1. 优先匹配 `space_tag` / `space_tag_bottom` 中 `type === 'location'` 的条目；
 * 2. 兜底匹配标签文案以 `IP属地` 开头的条目；
 * 3. 兼容潜在直出字段 `ip_location` / `location`。
 */
export function extractSpaceIpLocationFromCard(card: Record<string, Object> | null): string {
  if (card === null) {
    return '';
  }
  const fromPrimaryTop: string = extractLocationFromTagList(card['space_tag'], true);
  if (fromPrimaryTop !== '') {
    return fromPrimaryTop;
  }
  const fromPrimaryBottom: string = extractLocationFromTagList(card['space_tag_bottom'], true);
  if (fromPrimaryBottom !== '') {
    return fromPrimaryBottom;
  }
  const fromFallbackTop: string = extractLocationFromTagList(card['space_tag'], false);
  if (fromFallbackTop !== '') {
    return fromFallbackTop;
  }
  const fromFallbackBottom: string = extractLocationFromTagList(card['space_tag_bottom'], false);
  if (fromFallbackBottom !== '') {
    return fromFallbackBottom;
  }
  const directIp: string = normalizeSpaceIpLocation(readStr(card['ip_location']));
  if (directIp !== '') {
    return directIp;
  }
  return normalizeSpaceIpLocation(readStr(card['location']));
}

/**
 * 从 `/x/v2/space` 完整响应或 `data` 子对象中提取 UP 主 IP 属地（纯地区名）。
 */
export function extractSpaceIpLocationFromAppPayload(payload: Record<string, Object> | null): string {
  if (payload === null) {
    return '';
  }
  const dataObj: Record<string, Object> | null = readObj(payload['data']);
  const root: Record<string, Object> = dataObj !== null ? dataObj : payload;
  const cardObj: Record<string, Object> | null = readObj(root['card']);
  if (cardObj !== null) {
    const fromCard: string = extractSpaceIpLocationFromCard(cardObj);
    if (fromCard !== '') {
      return fromCard;
    }
  }
  return extractSpaceIpLocationFromCard(root);
}

/** App 空间接口返回鉴权失效错误码时，需要作废并强制刷新一次 access_key */
export function shouldRefreshAppSpaceAuth(code: number): boolean {
  return code === -101 || code === -663;
}

/** App 空间接口命中风控/限流时短退避，避免持续请求加重风控 */
export function isAppSpaceRateLimited(code: number, statusCode: number): boolean {
  return code === -412 || code === -799 || statusCode === 412;
}

/** 根据已登录态下是否获取到有效属地，返回对应内存缓存时长 */
export function resolveUpSpaceIpCacheTtlMs(ipLocation: string): number {
  return normalizeSpaceIpLocation(ipLocation) !== ''
    ? UP_SPACE_IP_POSITIVE_CACHE_TTL_MS
    : UP_SPACE_IP_EMPTY_CACHE_TTL_MS;
}
