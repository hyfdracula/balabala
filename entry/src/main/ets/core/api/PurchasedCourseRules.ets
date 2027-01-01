import { COURSE_PLAY_BASE } from '../../common/BiliLinkParser';
import { asNum, asObj, asStr } from '../../core/api/BiliApiJson';

export const PAID_COURSE_PAGE_SIZE: number = 10;
export const PAID_COURSE_LIST_URL: string = 'https://www.bilibili.com/cheese/mine/list';

export interface PurchasedCourse {
  id: number;
  title: string;
  cover: string;
  subtitle: string;
  url: string;
}

export interface PurchasedCoursePage {
  items: PurchasedCourse[];
  hasMore: boolean;
}

export interface CourseLesson {
  id: number;
  aid: number;
  cid: number;
  title: string;
  duration: number;
  label: string;
  playable: boolean;
}

export interface CourseDetail {
  title: string;
  subtitle: string;
  cover: string;
  lessons: CourseLesson[];
}

/** 课堂目录中 episode_can_view 为真也可能没有播放权，以服务端 playable 为准。 */
export function parseCourseDetail(raw: Record<string, Object> | null): CourseDetail | null {
  const data = raw !== null && raw['code'] === 0 ? asObj(raw['data']) : null;
  if (data === null || !Array.isArray(data['episodes'])) {
    return null;
  }
  const rows = data['episodes'] as Object[];
  const lessons: CourseLesson[] = [];
  const seen = new Set<number>();
  for (let i = 0; i < rows.length; i++) {
    const row = asObj(rows[i]);
    if (row === null) {
      continue;
    }
    const id = asNum(row['id']);
    if (!Number.isSafeInteger(id) || id <= 0 || seen.has(id)) {
      continue;
    }
    seen.add(id);
    const aid = asNum(row['aid']);
    const cid = asNum(row['cid']);
    lessons.push({
      id: id, aid: aid, cid: cid,
      title: asStr(row['title']).trim() || '第 ' + String(i + 1) + ' 课',
      duration: asNum(row['duration']),
      label: asStr(row['label']).trim(),
      playable: Number.isSafeInteger(aid) && aid > 0 && Number.isSafeInteger(cid) && cid > 0 &&
        (row['playable'] === true || asNum(row['playable']) === 1)
    });
  }
  return {
    title: asStr(data['title']).trim(),
    subtitle: asStr(data['subtitle']).trim(),
    cover: asStr(data['cover']).trim(),
    lessons: lessons
  };
}

export function initialCourseLesson(lessons: CourseLesson[], key: string): number {
  if (key.startsWith('ep')) {
    const id = Number(key.substring(2));
    return lessons.findIndex((lesson: CourseLesson) => lesson.id === id);
  }
  const first = lessons.findIndex((lesson: CourseLesson) => lesson.playable);
  return first >= 0 ? first : (lessons.length > 0 ? 0 : -1);
}

/** 已购列表的 id 是课堂季号。分页以服务端原始记录数为准，过滤、去重不能提前截断。 */
export function parsePurchasedCoursePage(
  raw: Record<string, Object> | null,
  page: number,
  previous: PurchasedCourse[]
): PurchasedCoursePage | null {
  if (raw === null || raw['code'] !== 0) {
    return null;
  }
  const data = asObj(raw['data']);
  if (data === null) {
    return null;
  }
  const total = asNum(data['total'], -1);
  const rows = data['data'];
  if (rows === null && total === 0 && page === 1) {
    return { items: [], hasMore: false };
  }
  if (!Array.isArray(rows) || (rows.length === 0 && total > (page - 1) * PAID_COURSE_PAGE_SIZE)) {
    return null;
  }
  const items: PurchasedCourse[] = page === 1 ? [] : previous.slice();
  const seen = new Set<number>(items.map((item: PurchasedCourse) => item.id));
  const oldCount = items.length;
  for (let i = 0; i < rows.length; i++) {
    const row = asObj(rows[i] as Object);
    if (row === null) {
      continue;
    }
    const id = asNum(row['id']);
    if (!Number.isSafeInteger(id) || id <= 0 || seen.has(id)) {
      continue;
    }
    seen.add(id);
    const invalid = asNum(row['status']) === -3;
    const expired = row['is_expired'] === true || asNum(row['is_expired']) === 1;
    const subtitle = asStr(row['update_info']).trim() || asStr(row['sub_title']).trim();
    items.push({
      id: id,
      title: asStr(row['title']).trim() || '课程 ' + String(id),
      cover: asStr(row['cover']).trim(),
      subtitle: invalid ? '课程已失效' : (expired ? '已过期' : subtitle),
      url: invalid ? '' : COURSE_PLAY_BASE + 'ss' + String(id)
    });
  }
  const more = total >= 0 ? page * PAID_COURSE_PAGE_SIZE < total : rows.length >= PAID_COURSE_PAGE_SIZE;
  if (rows.length > 0 && items.length === oldCount && (more || oldCount === 0)) {
    return null;
  }
  return { items: items, hasMore: more };
}

/** 同账号的新请求也须使旧回包失效，包括切集、关页和切号后切回。 */
export class CourseRequestScope {
  private account: string = '';
  private version: number = 0;

  reset(account: string): void {
    this.account = account;
    this.invalidate();
  }

  invalidate(): void {
    this.version++;
  }

  token(): number {
    return this.version;
  }

  sameAccount(account: string): boolean {
    return this.account === account;
  }

  isStale(seq: number, account?: string): boolean {
    return seq !== this.version || (account !== undefined && !this.sameAccount(account));
  }
}
