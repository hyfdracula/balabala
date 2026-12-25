import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { shouldCancelTouchPrewarmByMove } from '../feature/dynamic/DynamicSwipePolicy';

/**
 * 统一触屏预热位移防误触守卫（全仓视频/番剧/选集/动态卡片共用）：
 * - 鸿蒙 ArkUI 在 Scroll / PanGesture 接管触摸时往往仅派发 Down -> Move -> Up 而不派发 Cancel；
 * - 若仅在 TouchType.Cancel 取消 PlayPreloadCache.warmOnTouch / warmBangumi，每次滑屏都会在后台
 *   误拉取 512KB~4.2MB 的视频 206 分段，阻塞网络池并引发主线程掉帧；
 * - 本守卫在 Move 超过容差（10vp）或 Cancel 时立即撤销未确认预热并清空追踪态，Up 时仅解绑不取消，
 *   保留正常点击的秒开预热收益。
 */
export class TouchPrewarmGuard {
  private downX: number = 0;
  private downY: number = 0;
  private bvid: string = '';
  private cid: number = 0;
  private pgcSid: number = 0;
  private pgcEp: number = 0;

  clear(): void {
    if (this.bvid !== '') {
      PlayPreloadCache.cancelTouchPrewarm(this.bvid, this.cid);
      this.bvid = '';
      this.cid = 0;
    }
    if (this.pgcSid > 0 || this.pgcEp > 0) {
      PlayPreloadCache.cancelTouchBangumi(this.pgcSid, this.pgcEp);
      this.pgcSid = 0;
      this.pgcEp = 0;
    }
  }

  handleMediaTouch(
    ev: TouchEvent,
    bvid: string,
    cid: number = 0,
    qn?: number,
    pgcSid: number = 0,
    pgcEp: number = 0,
    blocked: boolean = false
  ): void {
    if (bvid === '' && pgcSid <= 0 && pgcEp <= 0) {
      return;
    }
    if (ev.type === TouchType.Down && ev.touches.length > 0) {
      if (blocked) {
        return;
      }
      this.clear();
      this.downX = ev.touches[0].displayX;
      this.downY = ev.touches[0].displayY;
      if (bvid !== '') {
        this.bvid = bvid;
        this.cid = cid;
        this.pgcSid = 0;
        this.pgcEp = 0;
        if (qn !== undefined) {
          PlayPreloadCache.warmOnTouch(bvid, cid, qn);
        } else {
          PlayPreloadCache.warmOnTouch(bvid, cid);
        }
      } else {
        this.bvid = '';
        this.cid = 0;
        this.pgcSid = pgcSid;
        this.pgcEp = pgcEp;
        PlayPreloadCache.warmBangumi(pgcSid, pgcEp, true);
      }
    } else if (ev.type === TouchType.Move && ev.touches.length > 0 &&
      (this.bvid !== '' || this.pgcSid > 0 || this.pgcEp > 0)) {
      if (shouldCancelTouchPrewarmByMove(
        this.downX,
        this.downY,
        ev.touches[0].displayX,
        ev.touches[0].displayY
      )) {
        this.clear();
      }
    } else if (ev.type === TouchType.Cancel) {
      this.clear();
    } else if (ev.type === TouchType.Up) {
      this.bvid = '';
      this.cid = 0;
      this.pgcSid = 0;
      this.pgcEp = 0;
    }
  }

  handleVideoTouch(ev: TouchEvent, bvid: string, cid: number = 0, qn?: number, blocked: boolean = false): void {
    this.handleMediaTouch(ev, bvid, cid, qn, 0, 0, blocked);
  }

  handleBangumiTouch(ev: TouchEvent, seasonId: number, epId: number, blocked: boolean = false): void {
    this.handleMediaTouch(ev, '', 0, undefined, seasonId, epId, blocked);
  }
}
