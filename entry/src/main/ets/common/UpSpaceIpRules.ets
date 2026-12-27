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
export const APP_SPACE_GUEST_RELATION_SENTINEL: number = -999;

export interface AppSpaceFollowedState {
  hasState: boolean;
  isFollowed: boolean;
}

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

function readFiniteNum(v: Object | undefined | null): number | null {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string') {
    const clean: string = v.trim();
    if (clean !== '') {
      const parsed: number = Number(clean);
      if (Number.isFinite(parsed)) {
        return parsed;
      }
    }
  }
  return null;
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

/**
 * 检测 App 空间接口 `/x/v2/space` 是否在 `code === 0` 下发生静默游客降级：
 * 实测传入失效/过期 `access_key` 时，服务端仍返回 `code: 0` 但把 `data.relation` 置为 `-999`
 * 并清空 `card.space_tag`；访问他人空间且未提取到有效属地时据此触发强制刷新 `access_key`。
 */
export function isAppSpaceGuestDegraded(
  payload: Record<string, Object> | null,
  targetMid: number,
  selfMid: number
): boolean {
  if (payload === null) {
    return false;
  }
  const dataObj: Record<string, Object> | null = readObj(payload['data']);
  const root: Record<string, Object> = dataObj !== null ? dataObj : payload;
  if (extractSpaceIpLocationFromAppPayload(root) !== '') {
    return false;
  }
  const topRel: number | null = readFiniteNum(root['relation']);
  if (topRel === APP_SPACE_GUEST_RELATION_SENTINEL && targetMid > 0 && (selfMid <= 0 || targetMid !== selfMid)) {
    return true;
  }
  return false;
}

/**
 * 解析 App 空间接口 `/x/v2/space` 中的权威关注态：
 * - 优先读取顶层数值 `data.relation`（`2`/`6` 为已关注，`-999` 视为游客态无权威关系）；
 * - 兼容 `card.relation` 为对象（如 `{ status: 2, is_follow: 1 }`）或数值的结构，避免把对象强转 0 误覆盖关注缓存。
 */
export function parseAppSpaceFollowedState(payload: Record<string, Object> | null): AppSpaceFollowedState {
  if (payload === null) {
    return { hasState: false, isFollowed: false };
  }
  const dataObj: Record<string, Object> | null = readObj(payload['data']);
  const root: Record<string, Object> = dataObj !== null ? dataObj : payload;
  const topRel: number | null = readFiniteNum(root['relation']);
  if (topRel !== null) {
    if (topRel === APP_SPACE_GUEST_RELATION_SENTINEL) {
      return { hasState: false, isFollowed: false };
    }
    return { hasState: true, isFollowed: topRel === 2 || topRel === 6 };
  }
  const cardObj: Record<string, Object> | null = readObj(root['card']);
  if (cardObj !== null) {
    const cardRelNum: number | null = readFiniteNum(cardObj['relation']);
    if (cardRelNum !== null) {
      if (cardRelNum === APP_SPACE_GUEST_RELATION_SENTINEL) {
        return { hasState: false, isFollowed: false };
      }
      return { hasState: true, isFollowed: cardRelNum === 2 || cardRelNum === 6 };
    }
    const cardRelObj: Record<string, Object> | null = readObj(cardObj['relation']);
    if (cardRelObj !== null) {
      const isFollow: number | null = readFiniteNum(cardRelObj['is_follow']);
      if (isFollow === 1 || cardRelObj['is_follow'] === true) {
        return { hasState: true, isFollowed: true };
      }
      const status: number | null = readFiniteNum(cardRelObj['status']);
      if (status === 2 || status === 6) {
        return { hasState: true, isFollowed: true };
      }
      if (status === 1 && (isFollow === 0 || cardRelObj['is_follow'] === false)) {
        return { hasState: true, isFollowed: false };
      }
    }
  }
  return { hasState: false, isFollowed: false };
}

/** 仅对已鉴权且未发生静默游客降级的响应写入内存缓存，防止降级空结果污染缓存 */
export function shouldCacheAppSpaceIpResult(authenticated: boolean, guestDegraded: boolean): boolean {
  return authenticated && !guestDegraded;
}

/**
 * 判定 UP 空间页在 `onShown()` 返回前台时是否应自动补刷资料/属地：
 * - 登录态身份变化（如未登录进入 -> 去登录后返回、切换账号、退出登录）；
 * - 已登录但首次加载未拿到 IP 属地（如冷启动换取 access_key 瞬态失败），允许自动补试 1 次。
 */
export function shouldRefreshUpSpaceInfoOnShown(
  hasLoadedInfo: boolean,
  currentIpLocation: string | undefined | null,
  isLoggedIn: boolean,
  loadedAuthTag: string,
  currentAuthTag: string,
  retryCount: number
): boolean {
  if (!hasLoadedInfo) {
    return false;
  }
  if (loadedAuthTag !== '' && currentAuthTag !== loadedAuthTag) {
    return true;
  }
  if (isLoggedIn && normalizeSpaceIpLocation(currentIpLocation) === '' && retryCount < 1) {
    return true;
  }
  return false;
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
