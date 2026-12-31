/**
 * 首页筛选「视频标签（tag）」纯逻辑辅助（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * - 统一校验并规范化标签列表（trim、去空、大小写不敏感去重、上限保护）；
 * - 解析 B 站 `/x/tag/archive/tags` 返回的标签数组，供按需标签补全缓存复用；
 * - 判断当前筛选配置是否需要为首页推荐流补全视频标签，避免未配置标签规则时产生额外请求。
 */

export const VIDEO_TAG_MAX_COUNT: number = 20;

function asRecord(raw: Object | undefined | null): Record<string, Object> | null {
  if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  return raw as Record<string, Object>;
}

function asText(raw: Object | undefined | null): string {
  if (typeof raw === 'string') {
    return (raw as string).trim();
  }
  return '';
}

/** 规范化持久化/内存中的视频标签字符串数组 */
export function normalizeVideoTagStrings(raw: Object | undefined | null): string[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const arr: Object[] = raw as Object[];
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < arr.length && out.length < VIDEO_TAG_MAX_COUNT; i++) {
    const item: Object = arr[i];
    if (typeof item !== 'string') {
      continue;
    }
    const clean: string = (item as string).trim();
    if (clean === '') {
      continue;
    }
    const key: string = clean.toLowerCase();
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(clean);
  }
  return out;
}

/** 解析 `/x/tag/archive/tags` 响应的 data 标签数组（仅取 tag_name） */
export function parseVideoTagNamesFromApi(data: Object | undefined | null): string[] {
  if (!Array.isArray(data)) {
    return [];
  }
  const arr: Object[] = data as Object[];
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < arr.length && out.length < VIDEO_TAG_MAX_COUNT; i++) {
    const rec: Record<string, Object> | null = asRecord(arr[i]);
    if (rec === null) {
      continue;
    }
    const name: string = asText(rec['tag_name']);
    if (name === '') {
      continue;
    }
    const key: string = name.toLowerCase();
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(name);
  }
  return out;
}

/** 当前筛选配置是否需要为指定作用域按需拉取视频标签（仅首页推荐流支持标签规则） */
export function filterNeedsVideoTagHydration(
  enabled: boolean,
  onlyTags: string[],
  blockedTags: string[],
  scope: string
): boolean {
  if (scope !== 'rcmd') {
    return false;
  }
  const hasBlocked: boolean = Array.isArray(blockedTags) && blockedTags.length > 0;
  const hasOnly: boolean = enabled && Array.isArray(onlyTags) && onlyTags.length > 0;
  return hasBlocked || hasOnly;
}

/** 视频标签缓存键（优先规范化 BV 号，缺 BV 时退回 aid） */
export function videoTagCacheKey(bvid: string, aid: number): string {
  const cleanBv: string = bvid.trim();
  if (cleanBv !== '') {
    return cleanBv.toLowerCase();
  }
  if (Number.isFinite(aid) && aid > 0) {
    return 'av_' + String(Math.floor(aid));
  }
  return '';
}
