import { RelationUserItem } from '../../common/Types';

/**
 * Pure search, filtering, and copy helpers for RelationsPage (我的关注 UP 主检索).
 *
 * Zero HarmonyOS SDK imports so every invariant is directly verifiable in Node unit tests.
 */

export const RELATIONS_SEARCH_DEBOUNCE_MS: number = 280;

export type RelationSearchStrategy = 'none' | 'server_all' | 'local_group';

export type RelationsEmptyActionKind = 'none' | 'clear_search' | 'search_all';

export interface RelationsEmptyCopy {
  title: string;
  desc: string;
  actionKind: RelationsEmptyActionKind;
  actionLabel: string;
}

/** 规范化关注列表搜索关键词：去除首尾空白并折叠连续空格。 */
export function normalizeRelationSearchQuery(raw: string): string {
  return raw.replace(/\s+/g, ' ').trim();
}

/**
 * 判断关注列表中的 UP 主是否命中搜索词（不区分大小写）：
 * - 匹配原昵称 `uname`；
 * - 匹配用户在 BalaBala 设置的本地 UP 备注 `localRemark`；
 * - 当输入纯数字时，同步匹配 UP 主 UID (`mid`)。
 */
export function matchesRelationUser(
  user: RelationUserItem,
  rawQuery: string,
  localRemark: string = ''
): boolean {
  const q: string = normalizeRelationSearchQuery(rawQuery);
  if (q === '') {
    return true;
  }
  const low: string = q.toLowerCase();
  if (user.uname !== '' && user.uname.toLowerCase().indexOf(low) >= 0) {
    return true;
  }
  const cleanRemark: string = localRemark.trim();
  if (cleanRemark !== '' && cleanRemark.toLowerCase().indexOf(low) >= 0) {
    return true;
  }
  if (/^\d+$/.test(q) && user.mid > 0 && String(user.mid).indexOf(q) >= 0) {
    return true;
  }
  return false;
}

/** 在本地用户列表中按昵称、本地备注与 UID 过滤，保持原有顺序。 */
export function filterRelationUsersLocal(
  items: RelationUserItem[],
  rawQuery: string,
  getRemark?: (mid: number) => string
): RelationUserItem[] {
  const q: string = normalizeRelationSearchQuery(rawQuery);
  if (q === '') {
    return items.slice();
  }
  const out: RelationUserItem[] = [];
  for (let i = 0; i < items.length; i++) {
    const u: RelationUserItem = items[i];
    const remark: string = getRemark !== undefined ? getRemark(u.mid) : '';
    if (matchesRelationUser(u, q, remark)) {
      out.push(u);
    }
  }
  return out;
}

/**
 * 合并服务端 `/x/relation/followings/search` 结果与本地已缓存关注项中命中的备注/UID/昵称项：
 * - 服务端返回顺序优先；
 * - 自动按 `mid` 去重，确保搜本地备注或 UID 时同样能找到已缓存的 UP 主。
 */
export function mergeRelationSearchResults(
  serverItems: RelationUserItem[],
  localCache: RelationUserItem[],
  rawQuery: string,
  getRemark?: (mid: number) => string
): RelationUserItem[] {
  const out: RelationUserItem[] = [];
  const seen: Set<number> = new Set<number>();
  for (let i = 0; i < serverItems.length; i++) {
    const u: RelationUserItem = serverItems[i];
    if (u.mid > 0 && !seen.has(u.mid)) {
      seen.add(u.mid);
      out.push(u);
    }
  }
  const q: string = normalizeRelationSearchQuery(rawQuery);
  if (q === '' || localCache.length === 0) {
    return out;
  }
  for (let i = 0; i < localCache.length; i++) {
    const u: RelationUserItem = localCache[i];
    if (u.mid <= 0 || seen.has(u.mid)) {
      continue;
    }
    const remark: string = getRemark !== undefined ? getRemark(u.mid) : '';
    if (matchesRelationUser(u, q, remark)) {
      seen.add(u.mid);
      out.push(u);
    }
  }
  return out;
}

/** 裁定当前关注页应采用的搜索策略：仅本人「关注」页启用搜索，全部关注走服务端检索，具体分组内走本地筛选。 */
export function resolveRelationSearchStrategy(
  mode: string,
  isSelf: boolean,
  activeTagId: number,
  rawQuery: string
): RelationSearchStrategy {
  if (mode !== 'following' || !isSelf) {
    return 'none';
  }
  if (normalizeRelationSearchQuery(rawQuery) === '') {
    return 'none';
  }
  return activeTagId < 0 ? 'server_all' : 'local_group';
}

/** 生成关注/粉丝/黑名单及搜索无结果时的空态文案与操作按钮。 */
export function resolveRelationsEmptyCopy(
  mode: string,
  emptyHint: string,
  searchStrategy: RelationSearchStrategy,
  rawQuery: string,
  activeGroupName: string
): RelationsEmptyCopy {
  const q: string = normalizeRelationSearchQuery(rawQuery);
  if (emptyHint !== '') {
    return {
      title: emptyHint,
      desc: '',
      actionKind: 'none',
      actionLabel: ''
    };
  }
  if (searchStrategy === 'local_group' && q !== '') {
    const groupLabel: string = activeGroupName.trim() !== '' ? ('「' + activeGroupName.trim() + '」') : '当前分组';
    return {
      title: '在' + groupLabel + '中未找到「' + q + '」',
      desc: '当前仅筛选已加载的分组关注，可切换至全部关注执行服务端搜索',
      actionKind: 'search_all',
      actionLabel: '在全部关注中搜索'
    };
  }
  if (searchStrategy === 'server_all' && q !== '') {
    return {
      title: '未找到与「' + q + '」相关的已关注 UP 主',
      desc: '可尝试更换昵称关键词、本地备注或 UID',
      actionKind: 'clear_search',
      actionLabel: '清空搜索'
    };
  }
  if (mode === 'blacklist') {
    return {
      title: 'B 站账号黑名单为空',
      desc: '',
      actionKind: 'none',
      actionLabel: ''
    };
  }
  if (mode === 'follower') {
    return {
      title: '暂无粉丝数据或已设隐私',
      desc: '',
      actionKind: 'none',
      actionLabel: ''
    };
  }
  return {
    title: '暂无关注列表',
    desc: '',
    actionKind: 'none',
    actionLabel: ''
  };
}

/** 生成列表底部全部加载完成时的统计文案。 */
export function resolveRelationsFooterSummary(
  searchStrategy: RelationSearchStrategy,
  visibleCount: number,
  activeGroupName: string
): string {
  const safeCount: number = Math.max(0, Math.floor(visibleCount));
  if (searchStrategy === 'server_all') {
    return '已显示全部匹配结果 · 共 ' + String(safeCount) + ' 人';
  }
  if (searchStrategy === 'local_group') {
    const groupLabel: string = activeGroupName.trim() !== '' ? activeGroupName.trim() : '当前分组';
    return groupLabel + '内匹配 ' + String(safeCount) + ' 人';
  }
  return '已加载全部 · 共 ' + String(safeCount) + ' 人';
}
