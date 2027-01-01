import { COURSE_PLAY_BASE } from '../../common/BiliLinkParser';
import { BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { CourseLesson, PAID_COURSE_LIST_URL, PAID_COURSE_PAGE_SIZE } from './PurchasedCourseRules';

export class BiliCourseApi {
  static paid(page: number): Promise<HttpJsonResult> {
    return BiliHttp.getJson('/pugv/pay/web/my/paid',
      { 'pn': String(page), 'ps': String(PAID_COURSE_PAGE_SIZE) }, { 'Referer': PAID_COURSE_LIST_URL });
  }

  static detail(key: string): Promise<HttpJsonResult> {
    const params: Record<string, string> = {};
    params[key.startsWith('ep') ? 'ep_id' : 'season_id'] = key.substring(2);
    return BiliHttp.getJson('/pugv/view/web/season', params, { 'Referer': COURSE_PLAY_BASE + key });
  }

  static play(lesson: CourseLesson, quality: number): Promise<HttpJsonResult> {
    return BiliHttp.getJson('/pugv/player/web/playurl', {
      'ep_id': String(lesson.id), 'cid': String(lesson.cid), 'avid': String(lesson.aid),
      'qn': String(quality), 'fnver': '0', 'fnval': '16'
    }, { 'Referer': COURSE_PLAY_BASE + 'ep' + String(lesson.id) });
  }

  static needsLogin(res: HttpJsonResult): boolean {
    return res.code === -101 || res.statusCode === 401;
  }
}
